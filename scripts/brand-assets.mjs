// Draws the app's icon, its Top Shelf pictures and the logo in the app from the shared brand kit
// (../portalcast-webui/brand). Run it by hand when the logo changes: `node scripts/brand-assets.mjs`; the pictures are in git.
// It needs portalcast-webui beside this repo, with its node_modules: they have the SVG renderer (sharp).
//
// Sizes: 400x240 and 1280x768 for the icon (Asset Catalog Format Reference, Brand Assets Type; HIG, App icons: 800x480 px),
// 1920x720 and 2320x720 for the Top Shelf (the same reference; HIG, Top Shelf), each of the latter also twice as large.
import fs from "node:fs";
import { createRequire } from "node:module";
import path from "node:path";

const root = path.resolve(import.meta.dirname, "..");
const webui = path.resolve(root, "../portalcast-webui");
const sharp = createRequire(path.join(webui, "package.json"))("sharp");
const catalog = path.join(root, "App/Assets.xcassets");

const kit = (name) => fs.readFileSync(path.join(webui, "brand/svg", name), "utf8");
const inside = (svg) => svg.slice(svg.indexOf(">") + 1, svg.lastIndexOf("</svg>"));
const symbol = kit("portalcast-symbol.svg");
const logo = kit("portalcast-logo.svg");
const [logoX, logoY, logoWidth, logoHeight] = /viewBox="([^"]+)"/.exec(logo)[1].split(" ").map(Number);

// The kit's symbol in the layers that move against each other when the icon has focus: the P with its arcs, and the play button.
const shapes = symbol.match(/<(?:circle|path)\b[^>]*\/>/g);
if (shapes.length !== 6 || !shapes[5].includes('fill="#fff"')) throw new Error("The symbol is drawn differently now: correct the layers here");
const definitions = /<defs>.*?<\/defs>/s.exec(symbol)[0];

const document = (width, height, content) =>
  `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}" viewBox="0 0 ${width} ${height}">${content}</svg>`;

/** The kit's dark ground (brand/build.sh), its light at `cx`, `cy`. */
const ground = (width, height, cx, cy, r) => document(width, height,
  `<defs><radialGradient id="g" cx="${cx}" cy="${cy}" r="${r}"><stop offset="0" stop-color="#1A2B55"/><stop offset=".6" stop-color="#0E1530"/>`
  + `<stop offset="1" stop-color="#080C1C"/></radialGradient></defs><rect width="${width}" height="${height}" fill="url(#g)"/>`);

/** Part of the symbol in the middle, 62 % of the height: the system cuts the edges of the upper layers in motion. */
const part = (width, height, elements) => {
  const scale = (height * 0.62) / 88;
  return document(width, height, `${definitions}<g transform="translate(${width / 2} ${height / 2}) scale(${scale}) translate(-53 -52)" `
    + `fill="none" stroke-linecap="round" stroke-linejoin="round">${elements.join("")}</g>`);
};

const layers = {
  Front: (w, h) => part(w, h, shapes.slice(5)),
  Middle: (w, h) => part(w, h, shapes.slice(0, 5)),
  Back: (w, h) => ground(w, h, "50%", "38%", "75%"),
};

const shelf = (width, height) => {
  const wide = 1000 * (height / 720);
  const scale = wide / logoWidth;
  return ground(width, height, "50%", "40%", "75%").replace("</svg>",
    `<g transform="translate(${(width - wide) / 2} ${(height - logoHeight * scale) / 2}) scale(${scale}) translate(${-logoX} ${-logoY})">${inside(logo)}</g></svg>`);
};

const info = { author: "xcode", version: 1 };
function json(folder, content) {
  fs.mkdirSync(folder, { recursive: true });
  fs.writeFileSync(path.join(folder, "Contents.json"), `${JSON.stringify({ ...content, info }, null, 2)}\n`);
}

async function png(file, svg, isOpaque) {
  const image = sharp(Buffer.from(svg));
  if (isOpaque) image.removeAlpha();
  const { width, height, size } = await image.png({ compressionLevel: 9, palette: false }).toFile(file);
  console.log(`${path.relative(catalog, file)}  ${width}x${height}  ${Math.round(size / 1024)} KB`);
}

/** One picture in its scales. */
async function imageSet(folder, name, [width, height], scales, draw, isOpaque, idioms = ["tv"]) {
  const files = scales.map((scale) => ({ scale, filename: scale === 1 ? `${name}.png` : `${name}@${scale}x.png` }));
  json(folder, { images: idioms.flatMap((idiom) => files.map(({ scale, filename }) => ({ filename, idiom, scale: `${scale}x` }))) });
  for (const { scale, filename } of files) await png(path.join(folder, filename), draw(width * scale, height * scale), isOpaque);
}

async function icon(folder, size, scales) {
  json(folder, { layers: Object.keys(layers).map((name) => ({ filename: `${name}.imagestacklayer` })) });
  for (const [name, draw] of Object.entries(layers)) {
    const layer = path.join(folder, `${name}.imagestacklayer`);
    json(layer, {});
    await imageSet(path.join(layer, "Content.imageset"), name.toLowerCase(), size, scales, draw, name === "Back");
  }
}

const brand = path.join(catalog, "AppIcon.brandassets");
fs.rmSync(brand, { recursive: true, force: true });
json(brand, {
  assets: [
    { filename: "AppStore.imagestack", idiom: "tv", role: "primary-app-icon", size: "1280x768" },
    { filename: "Icon.imagestack", idiom: "tv", role: "primary-app-icon", size: "400x240" },
    { filename: "TopShelfWide.imageset", idiom: "tv", role: "top-shelf-image-wide", size: "2320x720" },
    { filename: "TopShelf.imageset", idiom: "tv", role: "top-shelf-image", size: "1920x720" },
  ],
});
await icon(path.join(brand, "AppStore.imagestack"), [1280, 768], [1]);
await icon(path.join(brand, "Icon.imagestack"), [400, 240], [1, 2]);
await imageSet(path.join(brand, "TopShelfWide.imageset"), "wide", [2320, 720], [1, 2], shelf, true, ["tv", "tv-marketing"]);
await imageSet(path.join(brand, "TopShelf.imageset"), "shelf", [1920, 720], [1, 2], shelf, true, ["tv", "tv-marketing"]);

// The logo over the forms, 40 dp (80 points) high, and in the tabs, where it is smaller.
const height = 80;
await imageSet(path.join(catalog, "Logo.imageset"), "logo", [Math.round((height * logoWidth) / logoHeight), height], [1, 2],
  (w, h) => logo.replace("<svg ", `<svg width="${w}" height="${h}" `), false, ["universal"]);
