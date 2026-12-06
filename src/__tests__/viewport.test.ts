import { describe, expect, it } from 'vitest';
import {
  clampViewport,
  IDENTITY,
  normalizeMaxZoom,
  panBy,
  pinch,
  toCanvas,
  zoomAt,
} from '../geometry/viewport';

const size = { width: 300, height: 200 };

describe('normalizeMaxZoom', () => {
  it('turns zoom off for missing, small and broken values', () => {
    expect(normalizeMaxZoom(undefined)).toBe(1);
    expect(normalizeMaxZoom(0.5)).toBe(1);
    expect(normalizeMaxZoom(Number.NaN)).toBe(1);
    expect(normalizeMaxZoom(Number.POSITIVE_INFINITY)).toBe(1);
  });

  it('keeps values up to the cap and clamps above it', () => {
    expect(normalizeMaxZoom(3)).toBe(3);
    expect(normalizeMaxZoom(12)).toBe(5);
  });
});

describe('clampViewport', () => {
  it('keeps the view inside the canvas', () => {
    expect(clampViewport({ zoom: 2, x: 200, y: -10 }, size, 5)).toEqual({ zoom: 2, x: 150, y: 0 });
  });

  it('clamps the zoom to 1..maxZoom', () => {
    expect(clampViewport({ zoom: 9, x: 0, y: 0 }, size, 4).zoom).toBe(4);
    expect(clampViewport({ zoom: 0.5, x: 20, y: 20 }, size, 4)).toEqual(IDENTITY);
  });

  it('re-clamps the pan when the canvas shrinks', () => {
    expect(clampViewport({ zoom: 2, x: 150, y: 100 }, { width: 100, height: 100 }, 5)).toEqual({
      zoom: 2,
      x: 50,
      y: 50,
    });
  });
});

describe('pinch', () => {
  it('zooms around the fingers center', () => {
    const next = pinch(
      IDENTITY,
      { center: { x: 100, y: 100 }, distance: 50 },
      { center: { x: 100, y: 100 }, distance: 100 },
      size,
      5,
    );
    expect(next).toEqual({ zoom: 2, x: 50, y: 50 });
    expect(toCanvas(next, { x: 100, y: 100 })).toEqual({ x: 100, y: 100 });
  });

  it('pans with the center while the spread stays', () => {
    const start = { zoom: 2, x: 50, y: 50 };
    const next = pinch(
      start,
      { center: { x: 100, y: 100 }, distance: 80 },
      { center: { x: 80, y: 90 }, distance: 80 },
      size,
      5,
    );
    expect(next).toEqual({ zoom: 2, x: 60, y: 55 });
  });

  it('stops at maxZoom and at zoom 1', () => {
    const from = { center: { x: 0, y: 0 }, distance: 10 };
    expect(pinch(IDENTITY, from, { center: { x: 0, y: 0 }, distance: 100 }, size, 3).zoom).toBe(3);
    expect(pinch(IDENTITY, from, { center: { x: 0, y: 0 }, distance: 5 }, size, 3)).toEqual(
      IDENTITY,
    );
  });

  it('ignores a zero spread', () => {
    const at = { center: { x: 10, y: 10 }, distance: 0 };
    expect(pinch({ zoom: 2, x: 10, y: 10 }, at, at, size, 5)).toEqual({ zoom: 2, x: 10, y: 10 });
  });
});

describe('zoomAt', () => {
  it('keeps the point under the cursor', () => {
    const next = zoomAt(IDENTITY, 2, { x: 300, y: 200 }, size, 5);
    expect(next).toEqual({ zoom: 2, x: 150, y: 100 });
    expect(toCanvas(next, { x: 300, y: 200 })).toEqual({ x: 300, y: 200 });
  });
});

describe('panBy', () => {
  it('moves the content with the finger, in view units', () => {
    expect(panBy({ zoom: 2, x: 50, y: 50 }, -20, 10, size, 5)).toEqual({ zoom: 2, x: 60, y: 45 });
  });

  it('does nothing at zoom 1', () => {
    expect(panBy(IDENTITY, -20, -20, size, 5)).toEqual(IDENTITY);
  });
});

describe('toCanvas', () => {
  it('maps view points into canvas units', () => {
    expect(toCanvas({ zoom: 4, x: 10, y: 20 }, { x: 40, y: 8 })).toEqual({ x: 20, y: 22 });
  });
});
