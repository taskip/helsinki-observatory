# Central Helsinki map data

The observatory table uses a 6 × 4.5 km City of Helsinki snapshot centred on the city core. It reaches from Lauttasaari's eastern shore to Kulosaari, and from the southern islands to Pasila and Vallila. At 1:800 the table is 7.5 × 5.625 m. Floor mode scales the same map uniformly to the room's 19.6 m inner width, about 1:306, so it is 19.6 × 14.7 m with north toward the back wall. Terrain and buildings keep their proportions. The terrain then gets a height-field collider on the static world layer, so players walk on the relief. The collider samples every third mesh vertex, one point per 60 m of city or about 20 cm on the floor, which keeps contact cost low. Walking surfaces stay within a few centimetres of the drawn terrain. Buildings have no collision and stay walk-through. On the table the collider is off and the table itself is not solid. The street layer is the city's guide map. Buildings are surveyed footprint outlines extruded from register floor counts, standing on a 10 m terrain model. The **BUILDINGS** switch shows or hides the 3D layer so you can read streets under it. The **MARKERS** switch controls the separate synthetic transit layer. The **INFRA** switch shows or hides bridges and rail lines from OpenStreetMap, described below.

The bounding box is `383300,6669825,389300,6674325` in ETRS89 / TM35FIN (EPSG:3067), with its centre at `386300,6672075`. East is Godot +X and north is −Z. The guide map, footprints and terrain share the same bounds and table origin. The guide map is 2400 × 1800 px, 2.5 m per pixel.

## Scaling check

Footprint outlines drawn onto the guide map land on its building blocks to within one pixel (2.5 m) across the area, and horizontal and vertical scales match. Buildings that seem to spill over streets are a 3D viewing effect: a tall block seen at a low angle covers the street behind it. The renderer lights walls and roofs separately and sizes each building from its floor count, so street edges stay readable.

## Buildings

Buildings come from the `Rakennukset_alue_rekisteritiedot` layer, which carries the register floor count `i_kerrlkm`. The WFS returns at most 5,000 features per request, so the builder fetches a 2 × 2 grid of tiles and merges them by feature ID. It keeps complete exterior rings inside the bounds, including separate parts of multipolygons, and drops polygons that cross the border. Interior rings are omitted and local coordinates are rounded to decimeters. The 2026-12-05 extract has 5,353 footprints, and 4,052 of them have a floor count.

Height is floors × 3.3 m plus 1.5 m for the roof. Buildings without a count are drawn with two floors in a warmer wall tint. Roof forms and measured heights are outside this extract. Each building's base is the lowest terrain point under its outline.

The city service applies the request box in its native EPSG:3879 grid, which is rotated about 1.7° from EPSG:3067. Larger boxes therefore return more buildings just outside the edges. The builder drops those, so the in-bounds set is the same however the area is tiled.

## Terrain

The packaged terrain is `assets/terrain-10m.bin`, a 600 × 450 grid of 10 m cells. Values are little-endian int16 decimeters in N2000, with row 0 at the northern edge. The grid comes from the city's 1 m elevation model (`Korkeusmalli_2021_1m`, CC BY 4.0). The service reprojects to EPSG:3067 and returns a slightly larger envelope with non-square cells. The builder reads the GeoTIFF georeference and resamples it bilinearly onto the map's exact cell centres. This extract ranges from −4.8 to 45.2 m and has no missing cells. The table draws it from 20 m samples with 2× vertical exaggeration and treats heights below sea level as 0. Buildings stay at true scale.

## Bridges and rail

The city's elevation model is bare ground, so bridges are missing from the terrain and the guide map shows them only flat. The **INFRA** layer adds them from OpenStreetMap, together with rail, light rail, metro and tram lines at grade. The 2026-12-06 extract has 53 road bridge sections, 196 foot and cycle bridge sections, 48 rail and tram bridge sections, 302 rail lines, 1,177 tram line sections and 64 bridge deck outlines inside the bounds. Tunnels, covered ways and ways with a negative layer are left out, so most of the metro, which runs underground here, is not drawn.

OpenStreetMap has no deck heights. Each bridge way runs straight between the drawn terrain at its two ends and is raised where needed to stay 4 m above water or 1 m above land, with the clearance ramping in over 20 m from each end. Heights use the terrain's 2× exaggeration so decks meet their banks. Decks are 1.5 m thick slabs at true scale. Where OpenStreetMap has a bridge outline, it is drawn as a slab under the ways it carries. Widths come from `width` tags, otherwise from defaults by road class. Lines at grade follow the drawn terrain mesh, lifted 0.4 m. Bridges and rail have no collision in floor mode, like the buildings.

The data is © OpenStreetMap contributors under the [Open Database License](https://www.openstreetmap.org/copyright). The room credits it on the map panel and the table edge. `assets/infrastructure.json` is a derived database, so it stays under ODbL if it is redistributed separately from the game. Its format, counts, query and input hash are recorded under `infrastructure` in [source.json](../worlds/helsinki/assets/source.json).

## Floor-mode performance

Rendering costs the same in both modes, because the map mesh and buildings are identical and only scaled. The extra cost in floor mode was physics: the player's capsule against the terrain height field. Measured on the development PC with the XR Tools rig standing on the floor map, a physics tick took 3.4 ms with Godot's built-in 3D physics. The project now uses Jolt, as the school does, and the coarser collider, which brings it to 0.3 ms against 0.09 ms in table mode. The desktop player walking across the map dropped from 1.6 ms to 0.07 ms per tick.

The standalone rig raises XR Tools' ground drag from 5 to 60 in `client/xr_player.tscn`. With the default, the body crept downhill about 3 cm/s while standing on the gentle floor slopes. A host that mounts the package keeps its own player settings.

## Elevation sources for this area

Each request below covers the map bounds. The city service needs no key and returns a float32 GeoTIFF. Its envelope is slightly larger than requested, as described above.

| Grid | Source | Request for this area | Notes |
| --- | --- | --- | --- |
| 10 m | City of Helsinki | [600 × 450 GeoTIFF](https://kartta.hel.fi/ws/geoserver/avoindata/wcs?service=WCS&version=2.0.1&request=GetCoverage&coverageId=avoindata__Korkeusmalli_2021_1m&subsettingCrs=http://www.opengis.net/def/crs/EPSG/0/3067&outputCrs=http://www.opengis.net/def/crs/EPSG/0/3067&subset=E(383300,389300)&subset=N(6669825,6674325)&scalesize=i(600),j(450)&format=image/tiff) | About 3 MB. Packaged now. |
| 2 m | City of Helsinki | [3000 × 2250 GeoTIFF](https://kartta.hel.fi/ws/geoserver/avoindata/wcs?service=WCS&version=2.0.1&request=GetCoverage&coverageId=avoindata__Korkeusmalli_2021_1m&subsettingCrs=http://www.opengis.net/def/crs/EPSG/0/3067&outputCrs=http://www.opengis.net/def/crs/EPSG/0/3067&subset=E(383300,389300)&subset=N(6669825,6674325)&scalesize=i(3000),j(2250)&format=image/tiff) | About 27 MB. Use for detail tiles. |
| 1 m | City of Helsinki | [6000 × 4500 GeoTIFF](https://kartta.hel.fi/ws/geoserver/avoindata/wcs?service=WCS&version=2.0.1&request=GetCoverage&coverageId=avoindata__Korkeusmalli_2021_1m&subsettingCrs=http://www.opengis.net/def/crs/EPSG/0/3067&outputCrs=http://www.opengis.net/def/crs/EPSG/0/3067&subset=E(383300,389300)&subset=N(6669825,6674325)&scalesize=i(6000),j(4500)&format=image/tiff) | About 108 MB. Native resolution. |
| 10 m | National Land Survey (MML) | [Elevation model 10 m](https://www.maanmittauslaitos.fi/en/maps-and-spatial-data/datasets-and-interfaces/product-descriptions/elevation-model-10-m) | Nationwide, CC BY 4.0. Needs a free API key. |
| 2 m | National Land Survey (MML) | [Elevation model 2 m](https://www.maanmittauslaitos.fi/en/maps-and-spatial-data/datasets-and-interfaces/product-descriptions/elevation-model-2-m) | Nationwide, laser-scanned. Needs a free API key. |

The city's [dataset page](https://hri.fi/data/en/dataset/helsingin-korkeusmalli) describes the 1 m model, which covers the City of Helsinki only. The MML models are needed for the plan's 10 × 10 km and metropolitan extents beyond the city border. MML data can be downloaded through the [open data file service](https://asiointi.maanmittauslaitos.fi/karttapaikka/tiedostopalvelu) or its interfaces with a key from the [API key instructions](https://www.maanmittauslaitos.fi/en/rajapinnat/api-avaimen-ohje). Keep the key in private configuration.

Source and attribution in the room and asset metadata credit City of Helsinki, City Survey Services, under CC BY 4.0. The guide map is used as received. [City of Helsinki open geographic data](https://www.hel.fi/en/decision-making/information-on-helsinki/maps-and-geospatial-data/make-better-use-of-geospatial-data/open-geographic-data)

## Rebuild the packaged assets

The builder needs Node.js 24. On Windows without Node, run it in the WSL gateway's Node 24 image.

```powershell
node tools/build-helsinki-map.ts
```

```sh
docker run --rm -v /mnt/e/code/helsinki-observatory:/w -w /w --entrypoint node helsinki-observatory-gateway tools/build-helsinki-map.ts
```

By default the builder downloads one WMS image, one WCS elevation grid and four WFS tiles. It checks the CRS, feature counts, raster dimensions and elevation georeference before generating the assets. To rebuild from cached inputs, use `node tools/build-helsinki-map.ts <input-folder> <YYYY-MM-DD>`. The folder must hold `hki-map.png`, `hki-dem-10m.tif`, and `hki-buildings-0.geojson` through `hki-buildings-3.geojson`. Source URLs, input hashes, bounds, terrain encoding and transformations are recorded in [source.json](../worlds/helsinki/assets/source.json). The game loads this local package and runs without a map network request.

The bridges and rail layer has its own builder, which reads the bounds from `source.json`, queries the public Overpass API once and adds its metadata there. It leaves the city assets unchanged. To rebuild from a saved Overpass response, pass its path and the snapshot date.

```sh
docker run --rm -v /mnt/e/code/helsinki-observatory:/w -w /w --entrypoint node helsinki-observatory-gateway tools/build-helsinki-infrastructure.ts
```

## Transport overlay

In WSL mode, the client projects the mock tram and mock scheduled journey from longitude/latitude onto the same EPSG:3067 table, lifted just above the terrain. It accepts a session-scoped transport snapshot and ordered updates, and reconnects for a fresh snapshot after a sequence gap. Shapes outside this viewport are omitted rather than extending beyond the table. The city data is real while the vehicle and its scheduled path are synthetic. Live HSL data, street-level terrain, and tile streaming are separate milestones.
