import { describe, expect, it } from 'vitest';
import { IDENTITY } from '../geometry/viewport';
import { ZoomGesture } from '../web/zoomGesture';

const size = { width: 300, height: 200 };

describe('ZoomGesture', () => {
  it('needs two fingers to pinch', () => {
    const gesture = new ZoomGesture();
    gesture.addFinger(1, { x: 100, y: 100 });
    expect(gesture.startPinch(IDENTITY)).toBe(false);
    expect(gesture.active).toBe(false);
  });

  it('zooms as two fingers spread around their center', () => {
    const gesture = new ZoomGesture();
    gesture.addFinger(1, { x: 75, y: 100 });
    gesture.addFinger(2, { x: 125, y: 100 });
    expect(gesture.startPinch(IDENTITY)).toBe(true);
    const next = gesture.move(1, { x: 50, y: 100 }, IDENTITY, size, 5);
    expect(next?.zoom).toBe(1.5);
    // The canvas point under the old center (100, 100) sits under the new one (87.5, 100).
    expect(next?.x).toBeCloseTo(100 - 87.5 / 1.5);
    expect(next?.y).toBeCloseTo(100 - 100 / 1.5);
  });

  it('pans a zoomed canvas with one finger', () => {
    const gesture = new ZoomGesture();
    gesture.addFinger(7, { x: 100, y: 100 });
    gesture.startPan(7);
    expect(gesture.move(7, { x: 80, y: 120 }, { zoom: 2, x: 50, y: 50 }, size, 5)).toEqual({
      zoom: 2,
      x: 60,
      y: 40,
    });
  });

  it('ignores fingers outside the gesture', () => {
    const gesture = new ZoomGesture();
    gesture.addFinger(1, { x: 0, y: 0 });
    gesture.startPan(1);
    expect(gesture.move(2, { x: 5, y: 5 }, IDENTITY, size, 5)).toBeNull();
    gesture.addFinger(3, { x: 0, y: 0 });
    expect(gesture.move(3, { x: 5, y: 5 }, IDENTITY, size, 5)).toBeNull();
  });

  it('ends the pinch when a finger lifts', () => {
    const gesture = new ZoomGesture();
    gesture.addFinger(1, { x: 0, y: 0 });
    gesture.addFinger(2, { x: 10, y: 0 });
    gesture.startPinch(IDENTITY);
    gesture.removeFinger(2);
    expect(gesture.active).toBe(false);
    expect(gesture.fingerCount).toBe(1);
    expect(gesture.move(1, { x: 4, y: 4 }, IDENTITY, size, 5)).toBeNull();
  });
});
