#import "INKPadView.h"

#import <PencilKit/PencilKit.h>
#import <React/RCTBorderDrawing.h>
#import <React/RCTConversions.h>
#import <react/renderer/components/InkpadViewSpec/ComponentDescriptors.h>
#import <react/renderer/components/InkpadViewSpec/EventEmitters.h>
#import <react/renderer/components/InkpadViewSpec/Props.h>
#import <react/renderer/components/InkpadViewSpec/RCTComponentViewHelpers.h>

#import "INKBackgroundLoader.h"
#import "INKBrushes.h"
#import "INKCanvasView.h"
#import "INKColor.h"
#import "INKCommandQueue.h"
#import "INKImageExporter.h"
#import "INKStrokeCodec.h"
#import "RCTFabricComponentsPlugins.h"

using namespace facebook::react;

// Saving and loading run here one at a time, off the main thread.
static dispatch_queue_t INKDocumentQueue(void)
{
  static dispatch_queue_t queue;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    queue = dispatch_queue_create(
        "me.sectiontn.inkpad.document",
        dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
  });
  return queue;
}

@interface INKPadView () <RCTInkpadViewViewProtocol, PKCanvasViewDelegate>
@end

static NSString *INKInputName(UITouchType type)
{
  switch (type) {
    case UITouchTypePencil:
      return @"stylus";
    case UITouchTypeIndirectPointer:
      return @"mouse";
    default:
      return @"touch";
  }
}

@implementation INKPadView {
  UIView *_container;
  UIImageView *_imageView;
  INKCanvasView *_canvas;
  UIImage *_backgroundImage;
  NSString *_imageURI;
  NSUInteger _imageToken;
  BOOL _imageLoading;
  BOOL _coverFit;
  NSMutableArray<dispatch_block_t> *_afterImageLoad;
  INKBrushType _brushType;
  UIColor *_brushColor;
  CGFloat _brushSize;
  BOOL _erasing;
  // Kept for the view's lifetime, since undo can bring back any stroke.
  NSMutableDictionary<NSDate *, INKBrushInfo *> *_brushes;
  INKCommandQueue *_commands;
}

+ (ComponentDescriptorProvider)componentDescriptorProvider
{
  return concreteComponentDescriptorProvider<InkpadViewComponentDescriptor>();
}

// The canvas holds user content and undo history, so Fabric must not recycle it.
+ (BOOL)shouldBeRecycled
{
  return NO;
}

- (instancetype)initWithFrame:(CGRect)frame
{
  if (self = [super initWithFrame:frame]) {
    static const auto defaultProps = std::make_shared<const InkpadViewProps>();
    _props = defaultProps;

    _brushType = INKBrushTypePen;
    _brushColor = UIColor.blackColor;
    _brushSize = 3;
    _brushes = [NSMutableDictionary new];
    _commands = [INKCommandQueue new];
    _afterImageLoad = [NSMutableArray new];

    _container = [[UIView alloc] initWithFrame:frame];
    _imageView = [[UIImageView alloc] initWithFrame:_container.bounds];
    _imageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _imageView.contentMode = UIViewContentModeScaleAspectFit;
    _imageView.clipsToBounds = YES;
    [_container addSubview:_imageView];

    _canvas = [[INKCanvasView alloc] initWithFrame:_container.bounds];
    _canvas.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _canvas.delegate = self;
    _canvas.drawingPolicy = PKCanvasViewDrawingPolicyAnyInput;
    _canvas.backgroundColor = UIColor.clearColor;
    _canvas.opaque = NO;
    _canvas.scrollEnabled = NO;
    // PencilKit shows black ink as white in dark mode. The canvas keeps the colors it was given.
    _canvas.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
    [self applyTool];
    [_container addSubview:_canvas];

    self.contentView = _container;
  }
  return self;
}

- (void)updateProps:(Props::Shared const &)props oldProps:(Props::Shared const &)oldProps
{
  const auto &newProps = *std::static_pointer_cast<InkpadViewProps const>(props);

  switch (newProps.brushType) {
    case InkpadViewBrushType::Marker:
      _brushType = INKBrushTypeMarker;
      break;
    case InkpadViewBrushType::Highlighter:
      _brushType = INKBrushTypeHighlighter;
      break;
    default:
      _brushType = INKBrushTypePen;
  }
  _brushColor = RCTUIColorFromSharedColor(newProps.brushColor) ?: UIColor.blackColor;
  _brushSize = newProps.brushSize;
  _container.backgroundColor = RCTUIColorFromSharedColor(newProps.canvasColor) ?: UIColor.clearColor;
  _canvas.drawingGestureRecognizer.enabled = newProps.editable;
  _coverFit = newProps.backgroundFit == InkpadViewBackgroundFit::Cover;
  _imageView.contentMode = _coverFit ? UIViewContentModeScaleAspectFill : UIViewContentModeScaleAspectFit;
  NSString *imageURI =
      newProps.backgroundImageUri.empty() ? nil : [NSString stringWithUTF8String:newProps.backgroundImageUri.c_str()];
  if (imageURI != _imageURI && ![imageURI isEqualToString:_imageURI]) {
    [self loadBackground:imageURI];
  }
  _canvas.drawingPolicy = newProps.inputMode == InkpadViewInputMode::Stylus ? PKCanvasViewDrawingPolicyPencilOnly
                                                                            : PKCanvasViewDrawingPolicyAnyInput;
  _erasing = newProps.tool == InkpadViewTool::Erase;
  [self applyTool];

  [super updateProps:props oldProps:oldProps];
}

- (void)finalizeUpdates:(RNComponentViewUpdateMask)updateMask
{
  [super finalizeUpdates:updateMask];
  [self clipCanvasToBorder];
}

// PencilKit clips ink to the canvas rectangle, so a rounded border needs the inner border edge as a mask.
- (void)clipCanvasToBorder
{
  const auto metrics = _props->resolveBorderMetrics(_layoutMetrics);
  const auto &radii = metrics.borderRadii;
  RCTCornerRadii cornerRadii = {
      radii.topLeft.horizontal,
      radii.topLeft.vertical,
      radii.topRight.horizontal,
      radii.topRight.vertical,
      radii.bottomLeft.horizontal,
      radii.bottomLeft.vertical,
      radii.bottomRight.horizontal,
      radii.bottomRight.vertical,
  };
  if (RCTCornerRadiiAreEqualAndSymmetrical(cornerRadii) && cornerRadii.topLeftHorizontal <= 0) {
    _canvas.layer.mask = nil;
    return;
  }
  RCTCornerInsets insets = RCTGetCornerInsets(cornerRadii, RCTUIEdgeInsetsFromEdgeInsets(metrics.borderWidths));
  CGRect paddingBox = [self convertRect:RCTCGRectFromRect(_layoutMetrics.getPaddingFrame()) toView:_container];
  CGPathRef path = RCTPathCreateWithRoundedRect(paddingBox, insets, NULL, NO);
  CAShapeLayer *mask = [CAShapeLayer layer];
  mask.path = path;
  CGPathRelease(path);
  _container.layer.mask = mask;
}

- (void)loadBackground:(NSString *)uri
{
  _imageURI = uri;
  NSUInteger token = ++_imageToken;
  if (uri == nil) {
    [self showBackgroundImage:nil];
    return;
  }
  _imageLoading = YES;
  __weak INKPadView *weakSelf = self;
  [INKBackgroundLoader loadURI:uri
                    completion:^(UIImage *image, NSString *message) {
                      INKPadView *view = weakSelf;
                      if (view == nil || token != view->_imageToken) {
                        return;
                      }
                      [view showBackgroundImage:image];
                      if (message != nil) {
                        [view emitError:@"E_IMAGE_LOAD" message:message];
                      }
                    }];
}

// Exports that waited for the load run once the image is in place, or known to be missing.
- (void)showBackgroundImage:(UIImage *)image
{
  _backgroundImage = image;
  _imageView.image = image;
  _imageLoading = NO;
  NSArray<dispatch_block_t> *waiting = _afterImageLoad;
  _afterImageLoad = [NSMutableArray new];
  for (dispatch_block_t block in waiting) {
    block();
  }
}

- (void)applyTool
{
  _canvas.tool = _erasing ? [[PKEraserTool alloc] initWithEraserType:PKEraserTypeVector]
                          : INKMakeInkingTool(_brushType, _brushColor, _brushSize);
}

- (void)handleCommand:(const NSString *)commandName args:(const NSArray *)args
{
  RCTInkpadViewHandleCommand(self, commandName, args);
}

- (void)undo
{
  [_commands run:^{
    if (self->_canvas.undoManager.canUndo) {
      [self->_canvas.undoManager undo];
    }
  }];
}

- (void)redo
{
  [_commands run:^{
    if (self->_canvas.undoManager.canRedo) {
      [self->_canvas.undoManager redo];
    }
  }];
}

- (void)clear
{
  [_commands run:^{
    if (self->_canvas.drawing.strokes.count > 0) {
      [self replaceDrawing:[PKDrawing new]];
    }
  }];
}

// Registering the reverse inside the undo handler is what makes redo work.
- (void)replaceDrawing:(PKDrawing *)drawing
{
  PKDrawing *previous = _canvas.drawing;
  [_canvas.undoManager registerUndoWithTarget:self
                                      handler:^(INKPadView *target) {
                                        [target replaceDrawing:previous];
                                      }];
  _canvas.drawing = drawing;
}

- (void)resetZoom
{
}

- (void)getStrokes:(NSInteger)requestId
{
  [_commands run:^{
    PKDrawing *drawing = self->_canvas.drawing;
    NSDictionary<NSDate *, INKBrushInfo *> *brushes = [self->_brushes copy];
    CGSize size = self.bounds.size;
    __weak INKPadView *weakSelf = self;
    // A long drawing serializes to a large JSON string, and exporting already renders off the main thread.
    dispatch_async(INKDocumentQueue(), ^{
      NSString *json = [INKStrokeCodec encodeDrawing:drawing size:size brushes:brushes];
      dispatch_async(dispatch_get_main_queue(), ^{
        [weakSelf emitResult:requestId ok:YES payload:json errorCode:@"" message:@""];
      });
    });
  }];
}

- (void)setStrokes:(NSInteger)requestId json:(NSString *)json
{
  INKCommandSlot *slot = [_commands reserve];
  // Loading a saved drawing builds a stroke path per point, which is as heavy as encoding one.
  dispatch_async(INKDocumentQueue(), ^{
    NSString *errorCode = nil;
    NSString *message = nil;
    INKDecodedDrawing *decoded = [INKStrokeCodec decode:json errorCode:&errorCode message:&message];
    dispatch_async(dispatch_get_main_queue(), ^{
      [self->_commands fill:slot
                     action:^{
                       if (decoded == nil) {
                         [self emitResult:requestId ok:NO payload:@"" errorCode:errorCode message:message];
                         return;
                       }
                       [self->_brushes addEntriesFromDictionary:decoded.brushes];
                       [self replaceDrawing:decoded.drawing];
                       [self emitResult:requestId ok:YES payload:@"" errorCode:@"" message:@""];
                     }];
    });
  });
}

// A command can arrive before the props JS rendered with it, so the export brings the image it expects.
- (void)applyExportBackground:(NSString *)optionsJson
{
  NSData *data = [optionsJson dataUsingEncoding:NSUTF8StringEncoding];
  id parsed = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
  if (![parsed isKindOfClass:NSDictionary.class]) {
    return;
  }
  id uri = parsed[@"backgroundImageUri"];
  if ([uri isKindOfClass:NSString.class]) {
    NSString *next = [uri length] > 0 ? uri : nil;
    if (next != _imageURI && ![next isEqualToString:_imageURI]) {
      [self loadBackground:next];
    }
  }
  id color = parsed[@"backgroundColor"];
  if ([color isKindOfClass:NSString.class] && [color length] == 0) {
    _container.backgroundColor = UIColor.clearColor;
  } else if (INKIsHexColor(color)) {
    _container.backgroundColor = INKColorFromHex(color);
  }
  id fit = parsed[@"backgroundFit"];
  if ([fit isKindOfClass:NSString.class]) {
    _coverFit = [fit isEqualToString:@"cover"];
    _imageView.contentMode = _coverFit ? UIViewContentModeScaleAspectFill : UIViewContentModeScaleAspectFit;
  }
}

- (void)exportImage:(NSInteger)requestId optionsJson:(NSString *)optionsJson
{
  [self applyExportBackground:optionsJson];
  [_commands run:^{
    [self exportDrawing:self->_canvas.drawing requestId:requestId optionsJson:optionsJson];
  }];
}

// An export that waits for the background image keeps the drawing it was asked for.
- (void)exportDrawing:(PKDrawing *)drawing requestId:(NSInteger)requestId optionsJson:(NSString *)optionsJson
{
  __weak INKPadView *weakSelf = self;
  if (_imageLoading) {
    [_afterImageLoad addObject:^{
      [weakSelf exportDrawing:drawing requestId:requestId optionsJson:optionsJson];
    }];
    return;
  }
  [INKImageExporter exportDrawing:drawing
                       canvasSize:self.bounds.size
                      canvasColor:_container.backgroundColor ?: UIColor.clearColor
                  backgroundImage:_backgroundImage
                            cover:_coverFit
                      optionsJSON:optionsJson
                       completion:^(NSString *json, NSString *errorCode, NSString *message) {
                         dispatch_async(dispatch_get_main_queue(), ^{
                           INKPadView *view = weakSelf;
                           if (json != nil) {
                             [view emitResult:requestId ok:YES payload:json errorCode:@"" message:@""];
                           } else {
                             [view emitResult:requestId
                                           ok:NO
                                      payload:@""
                                    errorCode:errorCode ?: @"E_EXPORT_FAILED"
                                      message:message ?: @"export failed"];
                           }
                         });
                       }];
}

- (void)emitResult:(NSInteger)requestId
                ok:(BOOL)ok
           payload:(NSString *)payload
         errorCode:(NSString *)errorCode
           message:(NSString *)message
{
  if (!_eventEmitter) {
    return;
  }
  InkpadViewEventEmitter::OnInkResult event;
  event.requestId = (int)requestId;
  event.ok = ok;
  event.payload = std::string(payload.UTF8String);
  event.errorCode = std::string(errorCode.UTF8String);
  event.errorMessage = std::string(message.UTF8String);
  std::static_pointer_cast<const InkpadViewEventEmitter>(_eventEmitter)->onInkResult(event);
}

- (void)emitError:(NSString *)code message:(NSString *)message
{
  if (!_eventEmitter) {
    return;
  }
  InkpadViewEventEmitter::OnInkError event;
  event.code = std::string(code.UTF8String);
  event.message = std::string(message.UTF8String);
  std::static_pointer_cast<const InkpadViewEventEmitter>(_eventEmitter)->onInkError(event);
}

- (void)canvasViewDidBeginUsingTool:(PKCanvasView *)canvasView
{
  if (_eventEmitter && !_erasing) {
    std::static_pointer_cast<const InkpadViewEventEmitter>(_eventEmitter)->onInkStrokeStart({});
  }
}

- (void)canvasViewDidEndUsingTool:(PKCanvasView *)canvasView
{
  if (_eventEmitter && !_erasing) {
    std::static_pointer_cast<const InkpadViewEventEmitter>(_eventEmitter)->onInkStrokeEnd({});
  }
}

- (void)canvasViewDrawingDidChange:(PKCanvasView *)canvasView
{
  [self rememberNewStrokes];
  // Undo registration can land after this callback, so read the undo state on the next run loop turn.
  dispatch_async(dispatch_get_main_queue(), ^{
    [self emitChange];
  });
}

// A stroke PencilKit just added has no brush entry yet, so it takes the brush in use right now.
- (void)rememberNewStrokes
{
  for (PKStroke *stroke in _canvas.drawing.strokes) {
    NSDate *created = stroke.path.creationDate;
    if (_brushes[created] != nil) {
      continue;
    }
    INKBrushInfo *info = [INKBrushInfo new];
    info.type = _brushType;
    info.color = INKHexFromColor(_brushColor);
    info.size = _brushSize;
    info.input = INKInputName(_canvas.lastTouchType);
    BOOL stylus = [info.input isEqualToString:@"stylus"];
    info.hasPressure = stylus;
    info.hasTilt = stylus;
    info.hasOrientation = stylus;
    _brushes[created] = info;
  }
}

- (void)emitChange
{
  if (!_eventEmitter) {
    return;
  }
  InkpadViewEventEmitter::OnInkChange event;
  event.strokeCount = (int)_canvas.drawing.strokes.count;
  event.canUndo = _canvas.undoManager.canUndo;
  event.canRedo = _canvas.undoManager.canRedo;
  std::static_pointer_cast<const InkpadViewEventEmitter>(_eventEmitter)->onInkChange(event);
}

@end
