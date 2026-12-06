import type { Size } from './fit';

/** The visible part of the canvas: zoom, and the canvas point at the view's top-left corner. */
export type Viewport = { zoom: number; x: number; y: number };

export type Point = { x: number; y: number };

export const MAX_ZOOM = 5;

export const IDENTITY: Viewport = { zoom: 1, x: 0, y: 0 };

/** Below 1 or not finite turns zoom off; above the cap is clamped to it. */
export function normalizeMaxZoom(value: number | undefined): number {
  if (value === undefined || !Number.isFinite(value) || value < 1) return 1;
  return Math.min(value, MAX_ZOOM);
}

const clamp = (value: number, min: number, max: number) => Math.min(max, Math.max(min, value));

/** Keeps the zoom in 1..maxZoom and the view inside the canvas. */
export function clampViewport(viewport: Viewport, size: Size, maxZoom: number): Viewport {
  const zoom = clamp(viewport.zoom, 1, Math.max(1, maxZoom));
  return {
    zoom,
    x: clamp(viewport.x, 0, Math.max(0, size.width - size.width / zoom)),
    y: clamp(viewport.y, 0, Math.max(0, size.height - size.height / zoom)),
  };
}

/** Maps a point in view coordinates to canvas coordinates. */
export function toCanvas(viewport: Viewport, point: Point): Point {
  return { x: viewport.x + point.x / viewport.zoom, y: viewport.y + point.y / viewport.zoom };
}

/**
 * Moves the viewport for two fingers that went from one center and spread to another.
 * The canvas point under the first center ends up under the second one.
 */
export function pinch(
  start: Viewport,
  from: { center: Point; distance: number },
  to: { center: Point; distance: number },
  size: Size,
  maxZoom: number,
): Viewport {
  const anchor = toCanvas(start, from.center);
  const factor = from.distance > 0 && to.distance > 0 ? to.distance / from.distance : 1;
  const zoom = clamp(start.zoom * factor, 1, Math.max(1, maxZoom));
  return clampViewport(
    { zoom, x: anchor.x - to.center.x / zoom, y: anchor.y - to.center.y / zoom },
    size,
    maxZoom,
  );
}

/** Zooms by a factor and keeps the canvas point under `at` in place. */
export function zoomAt(
  viewport: Viewport,
  factor: number,
  at: Point,
  size: Size,
  maxZoom: number,
): Viewport {
  return pinch(
    viewport,
    { center: at, distance: 1 },
    { center: at, distance: factor },
    size,
    maxZoom,
  );
}

/** Moves the content with a drag of dx, dy view units. */
export function panBy(
  viewport: Viewport,
  dx: number,
  dy: number,
  size: Size,
  maxZoom: number,
): Viewport {
  return clampViewport(
    { zoom: viewport.zoom, x: viewport.x - dx / viewport.zoom, y: viewport.y - dy / viewport.zoom },
    size,
    maxZoom,
  );
}

export function sameViewport(a: Viewport, b: Viewport): boolean {
  return a.zoom === b.zoom && a.x === b.x && a.y === b.y;
}
