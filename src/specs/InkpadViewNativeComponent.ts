import type * as React from 'react';
import type { CodegenTypes, ColorValue, HostComponent, ViewProps } from 'react-native';
import { codegenNativeCommands, codegenNativeComponent } from 'react-native';

type EmptyEvent = Readonly<{}>;

type ChangeEvent = Readonly<{
  strokeCount: CodegenTypes.Int32;
  canUndo: boolean;
  canRedo: boolean;
}>;

type ErrorEvent = Readonly<{
  code: string;
  message: string;
}>;

type ViewportEvent = Readonly<{
  zoom: CodegenTypes.Float;
  x: CodegenTypes.Float;
  y: CodegenTypes.Float;
}>;

type ResultEvent = Readonly<{
  requestId: CodegenTypes.Int32;
  ok: boolean;
  payload: string;
  errorCode: string;
  errorMessage: string;
}>;

export interface NativeProps extends ViewProps {
  brushType?: CodegenTypes.WithDefault<'pen' | 'marker' | 'highlighter', 'pen'>;
  brushColor?: ColorValue;
  brushSize?: CodegenTypes.WithDefault<CodegenTypes.Float, 3>;
  tool?: CodegenTypes.WithDefault<'draw' | 'erase', 'draw'>;
  editable?: CodegenTypes.WithDefault<boolean, true>;
  canvasColor?: ColorValue;
  inputMode?: CodegenTypes.WithDefault<'any' | 'stylus', 'any'>;
  backgroundImageUri?: string;
  backgroundFit?: CodegenTypes.WithDefault<'contain' | 'cover', 'contain'>;
  maxZoom?: CodegenTypes.WithDefault<CodegenTypes.Float, 1>;
  onInkStrokeStart?: CodegenTypes.DirectEventHandler<EmptyEvent>;
  onInkStrokeEnd?: CodegenTypes.DirectEventHandler<EmptyEvent>;
  onInkChange?: CodegenTypes.DirectEventHandler<ChangeEvent>;
  onInkResult?: CodegenTypes.DirectEventHandler<ResultEvent>;
  onInkError?: CodegenTypes.DirectEventHandler<ErrorEvent>;
  onInkViewportChange?: CodegenTypes.DirectEventHandler<ViewportEvent>;
}

interface NativeCommands {
  undo: (viewRef: React.ComponentRef<HostComponent<NativeProps>>) => void;
  redo: (viewRef: React.ComponentRef<HostComponent<NativeProps>>) => void;
  clear: (viewRef: React.ComponentRef<HostComponent<NativeProps>>) => void;
  getStrokes: (
    viewRef: React.ComponentRef<HostComponent<NativeProps>>,
    requestId: CodegenTypes.Int32,
  ) => void;
  setStrokes: (
    viewRef: React.ComponentRef<HostComponent<NativeProps>>,
    requestId: CodegenTypes.Int32,
    json: string,
  ) => void;
  exportImage: (
    viewRef: React.ComponentRef<HostComponent<NativeProps>>,
    requestId: CodegenTypes.Int32,
    optionsJson: string,
  ) => void;
  resetZoom: (viewRef: React.ComponentRef<HostComponent<NativeProps>>) => void;
}

export const Commands: NativeCommands = codegenNativeCommands<NativeCommands>({
  supportedCommands: [
    'undo',
    'redo',
    'clear',
    'getStrokes',
    'setStrokes',
    'exportImage',
    'resetZoom',
  ],
});

export default codegenNativeComponent<NativeProps>('InkpadView') as HostComponent<NativeProps>;
