# Tiled Vegetation Indices

A Ruby on Rails web application that uses **[libvips](https://libvips.github.io/libvips/)** (via `ruby-vips`) and **[Leaflet](https://leafletjs.com/)** to compute and colorize [Vegetation Indices](https://en.wikipedia.org/wiki/Vegetation_Index) (VIs) on-the-fly over [map tiles](https://en.wikipedia.org/wiki/Tiled_web_map).

Inspired by how **[DroneDeploy](https://www.dronedeploy.com/)** renders interactive Plant Health maps, this open-source project demonstrates how platforms like **[WebODM](https://github.com/OpenDroneMap/WebODM)** can apply vegetation indices dynamically per tile without storing separate pre-rendered tile sets for every index.

## Approach

1. **Thumbnail statistics (`rake indices:statistics`):**
   - `VegetationIndex.generate_orthophoto_statistics` generates a 500px-wide thumbnail of each orthophoto so statistics can be computed quickly with low memory usage.
   - `VegetationIndex.index_statistics` evaluates each VI on the thumbnail, excludes transparent NoData pixels (`alpha == 0`) and non-finite values (`NaN`, `±Infinity`), and computes:
     - **`min` / `max`:** Robust **0.5th–99.5th** percentile display range (with a `±35%` heavy-tail cap around the clip span so skewed indices like `BAI` still fill the chart).
     - **`clipped_min` / `clipped_max`:** Exact **3rd–97th** percentile bounds for high-contrast default stretching.
     - **`histogram_256`:** 256-bin linear histogram across `[min, max]`, smoothed with a 1D Gaussian kernel (σ = 2.5) to eliminate 8-bit integer quantization artifacts.
   - Results are saved to `public/indices_statistics/<index>.json`.

2. **On-the-fly tile rendering (`/vegetation_index`):**
   - `VegetationIndexController#index` renders each requested tile on demand via `VegetationIndex.apply_index`, rescaling pixel values from `[min, max]` to `0..255` and applying a cached 256-entry `RdYlGn` lookup table (`Vips::Image#maplut`).
   - Responses include `Cache-Control` (`public, max-age=86400`), `ETag`, and `Last-Modified` headers so browsers and conditional `304` requests avoid redundant image processing.

3. **Interactive map & histogram (`map.js`):**
   - Loads the precomputed statistics JSON and draws a 256-bar **Chartist** histogram colored with `d3-scale-chromatic` (`RdYlGn`) alongside a dual-handle **Multirange** slider initialized at `[clipped_min, clipped_max]`.
   - Dragging the slider live-recolors the histogram bars and updates the min/max labels in real time; releasing reloads the Leaflet tile layer in place without resetting zoom or pan.

## Implemented Indices

### Enabled in UI & Statistics Task

**RGB based (`RGB`):**
- **VARI** — Visible Atmospherically Resistant Index
- **GLI** — Green Leaf Index
- **IOR** — Iron Oxide Ratio
- **NGRI** — Normalized Green-Red Difference Index

**NIR based (`RGN`):**
- **NDVI** — Normalized Difference Vegetation Index
- **BAI** — Burned Area Index
- **SAVI** — Soil-Adjusted Vegetation Index
- **MNLI** — Modified Nonlinear Vegetation Index
- **MSR** — Modified Simple Ratio
- **RDVI** — Renormalized Difference Vegetation Index
- **TDVI** — Transformed Difference Vegetation Index
- **OSAVI** — Optimized Soil-Adjusted Vegetation Index
- **LAI** — Leaf Area Index (SAVI-based)

### Additional Indices Defined in `VegetationIndex`

- **GNDVI** — Green Normalized Difference Vegetation Index (`RGN`)
- **GRVI** — Green Ratio Vegetation Index (`RGN`)
- **NDWI** — Normalized Difference Water Index (`RGN`)
- **CVI** — Chlorophyll Vegetation Index (`RGN`)
- **CI_G** — Green Chlorophyll Index (`RGN`)
- **EVI** — Enhanced Vegetation Index *(requires Red, Blue, and NIR bands)*

## Screen Captures

### RGB-based VARI

![RGB-based VARI map and histogram](https://raw.githubusercontent.com/dirceup/tiled-vegetation-indices/master/public/VARI.png)

### NIR-based NDVI

![NIR-based NDVI map and histogram](https://raw.githubusercontent.com/dirceup/tiled-vegetation-indices/master/public/NDVI.png)

## Getting Started

### Requirements
- **[Ruby](https://www.ruby-lang.org/en/)** `3.4.7`
- **[Ruby on Rails](https://rubyonrails.org/)** `~> 8.1.0`
- **[libvips](https://libvips.github.io/libvips/)** (used via [`ruby-vips`](https://github.com/libvips/ruby-vips) `~> 2.3`)

### Setup & Run

```bash
bundle install
bundle exec rake indices:statistics
bin/rails server
```

Then open `http://localhost:3000` in your browser.

## Where to Look

- [app/lib/vegetation_index.rb](app/lib/vegetation_index.rb) — VI formulas, NoData/non-finite filtering, percentile & Gaussian-smoothed histogram calculation, cached LUT, and per-tile rendering
- [app/lib/colormaps.rb](app/lib/colormaps.rb) — 256-entry `RdYlGn` RGB lookup table
- [app/controllers/vegetation_index_controller.rb](app/controllers/vegetation_index_controller.rb) — On-the-fly PNG tile endpoint with HTTP caching (`Cache-Control`, `ETag`, `Last-Modified`)
- [app/assets/javascripts/map.js](app/assets/javascripts/map.js) — Leaflet map, Chartist histogram, live-recoloring Multirange slider, and dynamic tile URL updates
- [lib/tasks/generate_indices_statistics.rake](lib/tasks/generate_indices_statistics.rake) — Rake task to regenerate `public/indices_statistics/*.json`

## JavaScript Libraries Used

- **[Leaflet 1.9.4](https://leafletjs.com/)**
- **[Chartist 2.4.0](https://chartist.dev/)**
- **[jQuery 3.8.0](https://jquery.com/)**
- **[Multirange](https://leaverou.github.io/multirange/)**
- **[d3-color 3.1.1](https://d3js.org/d3-color/)**
- **[d3-interpolate 3.0.2](https://d3js.org/d3-interpolate/)**
- **[d3-scale-chromatic 3.1.1](https://d3js.org/d3-scale-chromatic/)**
