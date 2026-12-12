import { createHash } from 'node:crypto';
import { mkdir, readFile, writeFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

// 6 × 4.5 km of central Helsinki in ETRS89 / TM35FIN (EPSG:3067), centred on the city core.
const root = fileURLToPath(new URL('../', import.meta.url));
const bounds = [383300, 6669825, 389300, 6674325];
const center = [386300, 6672075];
const mapSize = [2400, 1800]; // 2.5 m per pixel
const demCell = 10;
const demSize = [(bounds[2] - bounds[0]) / demCell, (bounds[3] - bounds[1]) / demCell];
const base = 'https://kartta.hel.fi/ws/geoserver/avoindata/';
const buildingLayer = 'avoindata:Rakennukset_alue_rekisteritiedot';
// The WFS caps one response at 5,000 features, so the extract is fetched as a 2 × 2 grid.
const tiles = [0, 1].flatMap((row) => [0, 1].map((column) => {
  const width = (bounds[2] - bounds[0]) / 2;
  const height = (bounds[3] - bounds[1]) / 2;
  return [bounds[0] + column * width, bounds[1] + row * height,
    bounds[0] + (column + 1) * width, bounds[1] + (row + 1) * height];
}));
const buildingUrls = tiles.map((tile) => base + 'wfs?' + new URLSearchParams({
  service: 'WFS', version: '1.0.0', request: 'GetFeature', typeName: buildingLayer,
  propertyName: 'i_kerrlkm,geom', srsName: 'EPSG:3067', bbox: tile.join(',') + ',EPSG:3067',
  outputFormat: 'application/json', maxFeatures: '5000',
}));
const mapUrl = base + 'wms?' + new URLSearchParams({
  service: 'WMS', version: '1.1.1', request: 'GetMap', layers: 'avoindata:Opaskartta_Helsinki',
  styles: '', srs: 'EPSG:3067', bbox: bounds.join(','), width: String(mapSize[0]),
  height: String(mapSize[1]), format: 'image/png',
});
export function elevationUrl(cell: number) {
  const crs = 'http://www.opengis.net/def/crs/EPSG/0/3067';
  return base + 'wcs?' + [
    'service=WCS', 'version=2.0.1', 'request=GetCoverage', 'coverageId=avoindata__Korkeusmalli_2021_1m',
    `subsettingCrs=${crs}`, `outputCrs=${crs}`, `subset=E(${bounds[0]},${bounds[2]})`,
    `subset=N(${bounds[1]},${bounds[3]})`,
    `scalesize=i(${(bounds[2] - bounds[0]) / cell}),j(${(bounds[3] - bounds[1]) / cell})`, 'format=image/tiff',
  ].join('&');
}
const demUrl = elevationUrl(demCell);

async function download(url: string) {
  const response = await fetch(url, { signal: AbortSignal.timeout(60_000) });
  if (!response.ok) throw new Error(`City service returned ${response.status} for ${url}`);
  return Buffer.from(await response.arrayBuffer());
}

// Reads a single-band, uncompressed float32 GeoTIFF, as returned by the city's GeoServer WCS.
function readElevation(tiff: Buffer) {
  const little = tiff.toString('latin1', 0, 2) === 'II';
  const u16 = (at: number) => little ? tiff.readUInt16LE(at) : tiff.readUInt16BE(at);
  const u32 = (at: number) => little ? tiff.readUInt32LE(at) : tiff.readUInt32BE(at);
  const f32 = (at: number) => little ? tiff.readFloatLE(at) : tiff.readFloatBE(at);
  const f64 = (at: number) => little ? tiff.readDoubleLE(at) : tiff.readDoubleBE(at);
  if (u16(2) !== 42) throw new Error('Expected a classic TIFF elevation grid');
  const ifd = u32(4);
  const tags = new Map<number, number[]>();
  const width = [0, 1, 1, 2, 4, 8, 1, 1, 2, 4, 8, 4, 8];
  for (let index = 0; index < u16(ifd); index++) {
    const entry = ifd + 2 + index * 12;
    const [tag, type, count] = [u16(entry), u16(entry + 2), u32(entry + 4)];
    const size = width[type] ?? 1;
    const at = size * count <= 4 ? entry + 8 : u32(entry + 8);
    const read = (i: number) => type === 3 ? u16(at + i * 2) : type === 12 ? f64(at + i * 8) : u32(at + i * 4);
    if ([3, 4, 12].includes(type)) tags.set(tag, Array.from({ length: count }, (_, i) => read(i)));
  }
  const one = (tag: number) => tags.get(tag)?.[0];
  const [columns, rows] = [one(256)!, one(257)!];
  if (!columns || !rows || one(258) !== 32 || one(339) !== 3 || (one(259) ?? 1) !== 1 || (one(277) ?? 1) !== 1) {
    throw new Error('Expected an uncompressed single-band float32 elevation grid');
  }
  const transform = tags.get(34264);
  const tie = tags.get(33922);
  const scale = tags.get(33550);
  const [cellE, east, cellN, north] = transform ? [transform[0], transform[3], -transform[5], transform[7]] :
    [scale?.[0], tie?.[3], scale?.[1], tie?.[4]];
  if (!(cellE! > 0 && cellN! > 0) || east! > bounds[0] || north! < bounds[3] ||
      east! + columns * cellE! < bounds[2] || north! - rows * cellN! > bounds[1]) {
    throw new Error(`Elevation grid does not cover the map bounds (${cellE}, ${cellN}, ${east}, ${north})`);
  }
  const values = new Float32Array(columns * rows);
  const tiled = tags.has(322);
  const blockWidth = tiled ? one(322)! : columns;
  const blockHeight = tiled ? one(323)! : one(278) ?? rows;
  const offsets = tags.get(tiled ? 324 : 273)!;
  const across = Math.ceil(columns / blockWidth);
  offsets.forEach((offset, block) => {
    const [left, top] = [(block % across) * blockWidth, Math.floor(block / across) * blockHeight];
    for (let y = 0; y < blockHeight && top + y < rows; y++) {
      for (let x = 0; x < blockWidth && left + x < columns; x++) {
        values[(top + y) * columns + left + x] = f32(offset + (y * blockWidth + x) * 4);
      }
    }
  });
  return { columns, rows, values, east: east!, north: north!, cellE: cellE!, cellN: cellN! };
}

// The service reprojects from its native EPSG:3879 grid and returns a slightly larger envelope
// with non-square cells, so resample it bilinearly onto the map's exact 10 m cell centres.
function resample(source: ReturnType<typeof readElevation>) {
  const valid = (value: number) => Number.isFinite(value) && value > -1000 && value < 1000;
  const at = (x: number, y: number) => source.values[
    Math.min(source.rows - 1, Math.max(0, y)) * source.columns + Math.min(source.columns - 1, Math.max(0, x))];
  const values = new Float32Array(demSize[0] * demSize[1]);
  for (let row = 0; row < demSize[1]; row++) {
    for (let column = 0; column < demSize[0]; column++) {
      const x = (bounds[0] + (column + 0.5) * demCell - source.east) / source.cellE - 0.5;
      const y = (source.north - (bounds[3] - (row + 0.5) * demCell)) / source.cellN - 0.5;
      const [x0, y0] = [Math.floor(x), Math.floor(y)];
      const [fx, fy] = [x - x0, y - y0];
      const corners = [[at(x0, y0), (1 - fx) * (1 - fy)], [at(x0 + 1, y0), fx * (1 - fy)],
        [at(x0, y0 + 1), (1 - fx) * fy], [at(x0 + 1, y0 + 1), fx * fy]].filter(([value]) => valid(value));
      const weight = corners.reduce((sum, [, w]) => sum + w, 0);
      values[row * demSize[0] + column] = weight > 0.25 ?
        corners.reduce((sum, [value, w]) => sum + value * w, 0) / weight : NaN;
    }
  }
  return { columns: demSize[0], rows: demSize[1], values };
}

type Point = [number, number];
type Feature = {
  id: string; properties: { i_kerrlkm: number | null };
  geometry: { type: 'Polygon' | 'MultiPolygon'; coordinates: Point[][] | Point[][][] };
};
const input = process.argv[2];
const snapshotDate = process.argv[3] ?? new Date().toISOString().slice(0, 10);
const [raster, elevation, ...geometry] = input ? await Promise.all([
  readFile(path.join(input, 'hki-map.png')), readFile(path.join(input, 'hki-dem-10m.tif')),
  ...tiles.map((_, index) => readFile(path.join(input, `hki-buildings-${index}.geojson`))),
]) : await Promise.all([download(mapUrl), download(demUrl), ...buildingUrls.map(download)]);
if (raster.subarray(0, 8).toString('hex') !== '89504e470d0a1a0a' ||
    raster.readUInt32BE(16) !== mapSize[0] || raster.readUInt32BE(20) !== mapSize[1]) {
  throw new Error(`Expected a ${mapSize[0]} by ${mapSize[1]} city map PNG`);
}
const features = new Map<string, Feature>();
for (const data of geometry) {
  const collection = JSON.parse(data.toString()) as {
    features: Feature[]; totalFeatures: number; crs: { properties: { name: string } };
  };
  if (collection.crs.properties.name !== 'urn:ogc:def:crs:EPSG::3067' ||
      collection.features.length !== collection.totalFeatures || collection.totalFeatures >= 5000) {
    throw new Error('Expected a complete EPSG:3067 building extract for every tile');
  }
  for (const feature of collection.features) features.set(feature.id, feature);
}
// Each footprint is [floors, x0, y0, x1, y1, ...]; floors is 0 when the register has no count.
const footprints: number[][] = [];
let withFloors = 0;
for (const { geometry: shape, properties } of features.values()) {
  const polygons = shape.type === 'Polygon' ? [shape.coordinates as Point[][]] : shape.coordinates as Point[][][];
  const floors = Number.isInteger(properties.i_kerrlkm) && properties.i_kerrlkm! > 0 ? properties.i_kerrlkm! : 0;
  for (const [outer] of polygons) {
    if (!outer?.every(([x, y]) => x >= bounds[0] && y >= bounds[1] && x <= bounds[2] && y <= bounds[3])) continue;
    const ring = outer.slice(0, -1).map(([x, y]) => [Math.round((x - center[0]) * 10), Math.round((y - center[1]) * 10)]);
    const unique = ring.filter(([x, y], i) => {
      const previous = ring.at(i - 1);
      return !previous || x !== previous[0] || y !== previous[1];
    });
    if (unique.length >= 3) {
      footprints.push([floors, ...unique.flat()]);
      if (floors) withFloors++;
    }
  }
}
if (!footprints.length) throw new Error('The extract contains no complete footprints');
const dem = resample(readElevation(elevation));
const heights = Buffer.alloc(dem.values.length * 2);
let [low, high, missing] = [Infinity, -Infinity, 0];
dem.values.forEach((value, index) => {
  const valid = Number.isFinite(value) && value > -1000 && value < 1000;
  if (!valid) missing++;
  else [low, high] = [Math.min(low, value), Math.max(high, value)];
  heights.writeInt16LE(valid ? Math.round(value * 10) : -32768, index * 2);
});
const sha256 = (data: Buffer) => createHash('sha256').update(data).digest('hex');
const output = path.join(root, 'worlds', 'helsinki', 'assets');
await mkdir(output, { recursive: true });
await writeFile(path.join(output, 'street-map.png'), raster);
await writeFile(path.join(output, 'footprints.json'), JSON.stringify(footprints) + '\n');
await writeFile(path.join(output, 'terrain-10m.bin'), heights);
await writeFile(path.join(output, 'source.json'), JSON.stringify({
  attribution: 'City of Helsinki, City Survey Services',
  license: 'CC BY 4.0',
  retrieved: snapshotDate,
  crs: 'EPSG:3067',
  bounds,
  center,
  units: 'Footprints: [floors, decimeters relative to center as easting, northing pairs]. Floors 0 means unknown.',
  inputFeatures: features.size,
  footprintCount: footprints.length,
  footprintsWithFloors: withFloors,
  terrain: {
    file: 'terrain-10m.bin', cell: demCell, columns: dem.columns, rows: dem.rows, heightSystem: 'N2000',
    encoding: 'int16 little-endian decimeters, row 0 at the northern edge, -32768 for no data',
    min: Math.round(low * 10) / 10, max: Math.round(high * 10) / 10, noData: missing,
  },
  changes: 'Complete exterior rings only, rounded to decimeters. Heights from register floor counts. ' +
    'Elevation from the city 1 m model, reprojected by the service and resampled bilinearly to 10 m cell centres.',
  sources: [
    { layer: 'Opaskartta_Helsinki', url: mapUrl, sha256: sha256(raster) },
    { layer: 'Korkeusmalli_2021_1m', url: demUrl, sha256: sha256(elevation) },
    ...buildingUrls.map((url, index) => ({ layer: buildingLayer.split(':')[1], url, sha256: sha256(geometry[index]) })),
  ],
}, null, 2) + '\n');
console.log(`Built ${footprints.length} footprints (${withFloors} with floor counts) from ${features.size} features; ` +
  `terrain ${dem.columns}x${dem.rows} at ${demCell} m, ${low.toFixed(1)}–${high.toFixed(1)} m, ${missing} no-data cells`);
