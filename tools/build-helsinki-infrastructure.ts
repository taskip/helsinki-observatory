import { createHash } from 'node:crypto';
import { readFile, writeFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

// Bridges and rail lines from OpenStreetMap for the packaged Helsinki map.
// Usage: node tools/build-helsinki-infrastructure.ts [cached-overpass.json] [YYYY-MM-DD]
// Reads bounds and centre from the packaged source.json, so it matches the city snapshot.
const root = fileURLToPath(new URL('../', import.meta.url));
const assets = path.join(root, 'worlds', 'helsinki', 'assets');
const sourcePath = path.join(assets, 'source.json');
const source = JSON.parse(await readFile(sourcePath, 'utf8'));
const bounds: number[] = source.bounds;
const center: number[] = source.center;
// A geographic box that contains the EPSG:3067 bounds with margin; results are clipped below.
const box = '60.140,24.870,60.200,25.020';
const overpass = 'https://overpass-api.de/api/interpreter';
const query = `[out:json][timeout:120];
(
  way["bridge"]["bridge"!="no"]["highway"](${box});
  way["bridge"]["bridge"!="no"]["railway"](${box});
  way["man_made"="bridge"](${box});
  way["railway"~"^(rail|light_rail|subway|tram)$"](${box});
);
out tags geom;`;

type Way = { type: 'way'; id: number; tags: Record<string, string>; geometry: { lat: number; lon: number }[] };
const input = process.argv[2];
const snapshotDate = process.argv[3] ?? new Date().toISOString().slice(0, 10);
const raw = input ? await readFile(input) : Buffer.from(await (await (async () => {
  const response = await fetch(overpass, {
    method: 'POST', body: new URLSearchParams({ data: query }),
    headers: { 'User-Agent': 'helsinki-observatory-map-builder' }, signal: AbortSignal.timeout(180_000),
  });
  if (!response.ok) throw new Error(`Overpass returned ${response.status}`);
  return response;
})()).arrayBuffer());
const data = JSON.parse(raw.toString()) as { elements: Way[]; osm3s?: { timestamp_osm_base?: string }; remark?: string };
if (data.remark) throw new Error(`Overpass remark: ${data.remark}`);
const ways = data.elements.filter((element) => element.type === 'way' && element.geometry?.length >= 2);
if (ways.length < 100) throw new Error(`Expected hundreds of ways, received ${ways.length}`);

// ETRS89 / TM35FIN (EPSG:3067): Transverse Mercator forward series on GRS80, as in helsinki_map.gd.
function project(lon: number, lat: number): [number, number] {
  const a0 = 6378137.0;
  const f = 1 / 298.257222101;
  const e2 = f * (2 - f);
  const ep2 = e2 / (1 - e2);
  const k = 0.9996;
  const phi = lat * Math.PI / 180;
  const c = ep2 * Math.cos(phi) ** 2;
  const t = Math.tan(phi) ** 2;
  const a = (lon - 27) * Math.PI / 180 * Math.cos(phi);
  const n = a0 / Math.sqrt(1 - e2 * Math.sin(phi) ** 2);
  const m = a0 * ((1 - e2 / 4 - 3 * e2 ** 2 / 64 - 5 * e2 ** 3 / 256) * phi
    - (3 * e2 / 8 + 3 * e2 ** 2 / 32 + 45 * e2 ** 3 / 1024) * Math.sin(2 * phi)
    + (15 * e2 ** 2 / 256 + 45 * e2 ** 3 / 1024) * Math.sin(4 * phi)
    - 35 * e2 ** 3 / 3072 * Math.sin(6 * phi));
  const east = 500000 + k * n * (a + (1 - t + c) * a ** 3 / 6 + (5 - 18 * t + t ** 2 + 72 * c - 58 * ep2) * a ** 5 / 120);
  const north = k * (m + n * Math.tan(phi) * (a ** 2 / 2 + (5 - t + 9 * c + 4 * c ** 2) * a ** 4 / 24
    + (61 - 58 * t + t ** 2 + 600 * c - 330 * ep2) * a ** 6 / 720));
  return [east, north];
}

type Point = [number, number];
const inside = ([x, y]: Point) => x >= bounds[0] && y >= bounds[1] && x <= bounds[2] && y <= bounds[3];
// Liang–Barsky: clips a polyline to the bounds and returns the pieces that remain inside.
function clip(line: Point[]): Point[][] {
  const pieces: Point[][] = [];
  let current: Point[] = [];
  for (let i = 1; i < line.length; i++) {
    const [[x0, y0], [x1, y1]] = [line[i - 1], line[i]];
    const [dx, dy] = [x1 - x0, y1 - y0];
    let [t0, t1] = [0, 1];
    const ok = [[-dx, x0 - bounds[0]], [dx, bounds[2] - x0], [-dy, y0 - bounds[1]], [dy, bounds[3] - y0]]
      .every(([p, q]) => {
        if (p === 0) return q >= 0;
        const r = q / p;
        if (p < 0) { if (r > t1) return false; t0 = Math.max(t0, r); } else { if (r < t0) return false; t1 = Math.min(t1, r); }
        return true;
      });
    if (!ok || t1 - t0 < 1e-9) { if (current.length > 1) pieces.push(current); current = []; continue; }
    const start: Point = [x0 + dx * t0, y0 + dy * t0];
    const end: Point = [x0 + dx * t1, y0 + dy * t1];
    if (!current.length || t0 > 0) { if (current.length > 1) pieces.push(current); current = [start]; }
    current.push(end);
    if (t1 < 1) { pieces.push(current); current = []; }
  }
  if (current.length > 1) pieces.push(current);
  return pieces;
}
const local = ([x, y]: Point) => [Math.round((x - center[0]) * 10), Math.round((y - center[1]) * 10)];

// Kinds: 1 road bridge, 2 foot or cycle bridge, 3 rail or tram bridge, 4 rail at grade, 5 tram at grade.
const footways = new Set(['footway', 'cycleway', 'path', 'pedestrian', 'steps', 'bridleway', 'track']);
const roadWidths: Record<string, number> = {
  motorway: 16, trunk: 14, primary: 14, secondary: 11, tertiary: 9, motorway_link: 7, trunk_link: 7,
  primary_link: 7, secondary_link: 7, tertiary_link: 7, residential: 7, unclassified: 7, living_street: 6, service: 5,
};
const skipHighways = new Set(['proposed', 'construction', 'platform', 'corridor', 'elevator', 'raceway', 'bus_stop']);
const railways = new Set(['rail', 'light_rail', 'subway', 'tram', 'narrow_gauge', 'funicular', 'monorail']);
const underground = (tags: Record<string, string>) =>
  (tags.tunnel && tags.tunnel !== 'no') || tags.covered === 'yes' || tags.indoor === 'yes' || Number(tags.layer) < 0;

const lines: number[][] = [];
const decks: number[][] = [];
const counts = { road: 0, foot: 0, rail: 0, railLine: 0, tramLine: 0, decks: 0, clippedOrOutside: 0 };
for (const way of ways) {
  const tags = way.tags ?? {};
  const points = way.geometry.map(({ lon, lat }) => project(lon, lat));
  if (tags.man_made === 'bridge') {
    const ring = points.slice(0, -1);
    if (points.length >= 4 && ring.every(inside)) {
      decks.push([Number.parseInt(tags.layer ?? '1') || 1, ...ring.flatMap((point) => local(point))]);
      counts.decks++;
    }
    continue;
  }
  if (underground(tags)) continue;
  const bridge = Boolean(tags.bridge && tags.bridge !== 'no');
  let kind = 0;
  let width = 0;
  if (tags.railway && railways.has(tags.railway)) {
    kind = bridge ? 3 : tags.railway === 'tram' ? 5 : 4;
    width = tags.railway === 'tram' ? 3 : 4;
  } else if (bridge && tags.highway && !skipHighways.has(tags.highway)) {
    kind = footways.has(tags.highway) ? 2 : 1;
    width = kind === 2 ? 3.5 : roadWidths[tags.highway] ?? 7;
  }
  if (!kind) continue;
  const tagged = Number.parseFloat(tags.width ?? tags['est_width'] ?? '');
  if (Number.isFinite(tagged) && tagged > 1 && tagged < 60) width = tagged;
  const layer = Math.max(1, Math.min(5, Number.parseInt(tags.layer ?? '1') || 1));
  const pieces = clip(points);
  if (pieces.length !== 1 || pieces[0].length !== points.length) counts.clippedOrOutside++;
  for (const piece of pieces) {
    lines.push([kind, bridge ? layer : 0, Math.round(width * 10), ...piece.flatMap((point) => local(point))]);
    if (kind === 1) counts.road++;
    else if (kind === 2) counts.foot++;
    else if (kind === 3) counts.rail++;
    else if (kind === 4) counts.railLine++;
    else counts.tramLine++;
  }
}
if (!counts.road || !counts.rail || !counts.railLine || !counts.decks) {
  throw new Error(`Unexpectedly sparse extract: ${JSON.stringify(counts)}`);
}

await writeFile(path.join(assets, 'infrastructure.json'), JSON.stringify({ lines, decks }) + '\n');
source.infrastructure = {
  file: 'infrastructure.json',
  attribution: '© OpenStreetMap contributors',
  license: 'ODbL 1.0',
  licenseUrl: 'https://www.openstreetmap.org/copyright',
  retrieved: snapshotDate,
  osmBase: data.osm3s?.timestamp_osm_base ?? null,
  units: 'lines: [kind, layer, width decimeters, x0, y0, ...]; decks: [layer, x0, y0, ...]; ' +
    'coordinates in decimeters relative to center as easting, northing. Kinds: 1 road bridge, ' +
    '2 foot or cycle bridge, 3 rail or tram bridge, 4 rail, light rail or metro at grade, 5 tram at grade. Layer 0 is at grade.',
  changes: 'Projected to EPSG:3067 and clipped to the bounds. Tunnels, covered and negative-layer ways omitted. ' +
    'Bridge outlines kept only when wholly inside. Widths from tags, otherwise defaults by road class.',
  counts,
  source: { url: overpass, query, sha256: createHash('sha256').update(raw).digest('hex') },
};
await writeFile(sourcePath, JSON.stringify(source, null, 2) + '\n');
console.log(`Built infrastructure: ${JSON.stringify(counts)} from ${ways.length} ways`);
