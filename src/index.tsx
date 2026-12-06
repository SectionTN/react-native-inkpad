export type { InkBrush, InkDocument, InkStroke, InputType } from './document';
export { validateDocument } from './document';
export { ErrorCode, InkpadError } from './errors';
export { InkCanvas } from './InkCanvas';
export { renderImage } from './render/renderImage';
export { renderSVG } from './render/renderSVG';
export type {
  Background,
  BackgroundFit,
  Brush,
  BrushType,
  ImageOptions,
  ImageResult,
  InkCanvasProps,
  InkCanvasRef,
  InkState,
  InputMode,
  RenderImageOptions,
  RenderSVGOptions,
  SvgOptions,
  Trim,
  Viewport,
} from './types';
