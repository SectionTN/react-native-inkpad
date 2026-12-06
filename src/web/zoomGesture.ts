import type { Size } from '../geometry/fit';
import { type Point, panBy, pinch, type Viewport } from '../geometry/viewport';

type Spread = { center: Point; distance: number };

type State =
  | { kind: 'pinch'; ids: [number, number]; start: Viewport; from: Spread }
  | { kind: 'pan'; id: number; last: Point };

function spreadOf(a: Point, b: Point): Spread {
  return {
    center: { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 },
    distance: Math.hypot(b.x - a.x, b.y - a.y),
  };
}

/** Tracks fingers on the canvas and turns two into a pinch, or one into a pan. Points are in view units. */
export class ZoomGesture {
  private readonly fingers = new Map<number, Point>();
  private state: State | null = null;

  get active(): boolean {
    return this.state !== null;
  }

  get fingerCount(): number {
    return this.fingers.size;
  }

  owns(pointerId: number): boolean {
    const state = this.state;
    if (!state) return false;
    return state.kind === 'pan' ? state.id === pointerId : state.ids.includes(pointerId);
  }

  addFinger(pointerId: number, point: Point): void {
    this.fingers.set(pointerId, point);
  }

  /** Starts a pinch with the first two fingers down. Returns false with fewer than two. */
  startPinch(viewport: Viewport): boolean {
    const [first, second] = [...this.fingers.entries()];
    if (!first || !second) return false;
    this.state = {
      kind: 'pinch',
      ids: [first[0], second[0]],
      start: viewport,
      from: spreadOf(first[1], second[1]),
    };
    return true;
  }

  startPan(pointerId: number): boolean {
    const point = this.fingers.get(pointerId);
    if (!point) return false;
    this.state = { kind: 'pan', id: pointerId, last: point };
    return true;
  }

  /** The viewport after this finger moved, or null when the finger is not part of the gesture. */
  move(
    pointerId: number,
    point: Point,
    viewport: Viewport,
    size: Size,
    maxZoom: number,
  ): Viewport | null {
    if (!this.fingers.has(pointerId)) return null;
    this.fingers.set(pointerId, point);
    const state = this.state;
    if (state?.kind === 'pan' && state.id === pointerId) {
      const next = panBy(viewport, point.x - state.last.x, point.y - state.last.y, size, maxZoom);
      state.last = point;
      return next;
    }
    if (state?.kind === 'pinch' && state.ids.includes(pointerId)) {
      const a = this.fingers.get(state.ids[0]);
      const b = this.fingers.get(state.ids[1]);
      if (!a || !b) return null;
      return pinch(state.start, state.from, spreadOf(a, b), size, maxZoom);
    }
    return null;
  }

  /** Forgets the finger; a pinch that loses a finger ends and the other finger does nothing more. */
  removeFinger(pointerId: number): void {
    this.fingers.delete(pointerId);
    if (this.owns(pointerId)) this.state = null;
  }

  reset(): void {
    this.fingers.clear();
    this.state = null;
  }
}
