import {
  FlutterPlugin,
  FlutterPluginBinding,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
  EventChannel,
  EventSink,
  StreamHandler,
  FlutterManager,
} from '@ohos/flutter_ohos';
import pasteboard from '@ohos.pasteboard';
import image from '@ohos.multimedia.image';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { abilityAccessCtrl, PermissionRequestResult, Permissions } from '@kit.AbilityKit';

const LOG_DOMAIN: number = 0xFF00;
const LOG_TAG: string = 'ClipboardPlugin';
const IMAGE_PNG_MIME_TYPE: string = 'image/png';
const READ_PASTEBOARD_PERMISSION: Permissions = 'ohos.permission.READ_PASTEBOARD';

/**
 * ClipboardPlugin for HarmonyOS
 * Supports text, HTML, and image clipboard operations with monitoring
 */
export default class ClipboardPlugin implements FlutterPlugin, MethodCallHandler, StreamHandler {
  private methodChannel: MethodChannel | null = null;
  private eventChannel: EventChannel | null = null;
  private eventSink: EventSink | null = null;
  private updateCallback: (() => void) | null = null;
  private systemPasteboard: pasteboard.SystemPasteboard = pasteboard.getSystemPasteboard();

  constructor() {
  }

  getUniqueClassName(): string {
    return "ClipboardPlugin";
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    hilog.debug(LOG_DOMAIN, LOG_TAG, 'onAttachedToEngine called');
    
    // Register MethodChannel
    this.methodChannel = new MethodChannel(binding.getBinaryMessenger(), "net.cubiclab.clipboard/methods");
    this.methodChannel.setMethodCallHandler(this);
    hilog.info(LOG_DOMAIN, LOG_TAG, 'MethodChannel registered name=%{public}s', 'net.cubiclab.clipboard/methods');

    // Register EventChannel
    this.eventChannel = new EventChannel(binding.getBinaryMessenger(), "net.cubiclab.clipboard/events");
    this.eventChannel.setStreamHandler(this);
    hilog.info(LOG_DOMAIN, LOG_TAG, 'EventChannel registered name=%{public}s', 'net.cubiclab.clipboard/events');
  }

  onDetachedFromEngine(binding: FlutterPluginBinding): void {
    hilog.debug(LOG_DOMAIN, LOG_TAG, 'onDetachedFromEngine called');
    
    // Stop monitoring if active
    this.stopMonitoringInternal();
    
    if (this.methodChannel != null) {
      this.methodChannel.setMethodCallHandler(null);
    }
    this.methodChannel = null;
    
    if (this.eventChannel != null) {
      this.eventChannel.setStreamHandler(null);
    }
    this.eventChannel = null;
    this.eventSink = null;
  }

  // MethodChannel handler
  onMethodCall(call: MethodCall, result: MethodResult): void {
    hilog.info(LOG_DOMAIN, LOG_TAG, 'onMethodCall entry method=%{public}s', call.method);
    
    switch (call.method) {
      case "copy":
        this.handleCopy(call, result);
        break;
      case "paste":
        this.handlePaste(call, result);
        break;
      case "copyRichText":
        this.handleCopyRichText(call, result);
        break;
      case "pasteRichText":
        this.handlePasteRichText(call, result);
        break;
      case "copyMultiple":
        this.handleCopyMultiple(call, result);
        break;
      case "copyImage":
        this.handleCopyImage(call, result);
        break;
      case "pasteImage":
        this.handlePasteImage(call, result);
        break;
      case "getContentType":
        this.handleGetContentType(call, result);
        break;
      case "hasData":
        this.handleHasData(call, result);
        break;
      case "getDataSize":
        this.handleGetDataSize(call, result);
        break;
      case "clear":
        this.handleClear(call, result);
        break;
      case "startMonitoring":
        this.handleStartMonitoring(result);
        break;
      case "stopMonitoring":
        this.handleStopMonitoring(result);
        break;
      default:
        hilog.warn(LOG_DOMAIN, LOG_TAG, 'Unknown method: %{public}s', call.method);
        result.notImplemented();
        break;
    }
  }

  // EventChannel handlers
  onListen(args: Object, events: EventSink): void {
    hilog.info(LOG_DOMAIN, LOG_TAG, 'onListen called eventSink attaching');
    this.eventSink = events;
  }

  onCancel(args: Object): void {
    hilog.info(LOG_DOMAIN, LOG_TAG, 'onCancel called eventSink detaching');
    this.stopMonitoringInternal();
    this.eventSink = null;
  }

  // ==================== Method implementations ====================

  private handleCopy(call: MethodCall, result: MethodResult): void {
    this.handleCopyAsync(call, result);
  }

  private async handleCopyAsync(call: MethodCall, result: MethodResult): Promise<void> {
    try {
      const args = call.args as Map<string, Object>;
      const text = (args.get("text") as Object) as string;
      
      hilog.info(LOG_DOMAIN, LOG_TAG, 'handleCopy args textLength=%{public}d', text?.length ?? 0);
      
      if (text === null || text === undefined || text === "") {
        hilog.error(LOG_DOMAIN, LOG_TAG, 'handleCopy: EMPTY_TEXT');
        result.error("EMPTY_TEXT", "Text cannot be empty", null);
        return;
      }

      // Create pasteData with text/plain MIME type
      const pasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      hilog.info(LOG_DOMAIN, LOG_TAG, 'handleCopy setData start mime=%{public}s', pasteboard.MIMETYPE_TEXT_PLAIN);
      await this.systemPasteboard.setData(pasteData);

      hilog.info(LOG_DOMAIN, LOG_TAG, 'handleCopy success textLength=%{public}d', text.length);
      result.success(true);
    } catch (err) {
      const errorMsg = (err as Error).message ?? 'Unknown error';
      hilog.error(LOG_DOMAIN, LOG_TAG, 'handleCopy error: %{public}s', errorMsg);
      result.error("COPY_ERROR", errorMsg, null);
    }
  }

  private handlePaste(call: MethodCall, result: MethodResult): void {
    this.handlePasteAsync(call, result);
  }

  private async handlePasteAsync(call: MethodCall, result: MethodResult): Promise<void> {
    try {
      hilog.info(LOG_DOMAIN, LOG_TAG, 'handlePaste getData start');
      const hasPermission = await this.ensureReadPasteboardPermission('handlePaste');
      if (!hasPermission) {
        hilog.error(LOG_DOMAIN, LOG_TAG, 'handlePaste permission denied');
        result.error('PERMISSION_DENIED', 'READ_PASTEBOARD permission denied', null);
        return;
      }
      
      const pasteData = await this.systemPasteboard.getData();
      const text = pasteData.getPrimaryText();
      
      hilog.info(LOG_DOMAIN, LOG_TAG, 'handlePaste getData success textLength=%{public}d', text?.length ?? 0);
      
      const resultMap = new Map<string, Object>();
      resultMap.set("text", text ?? "");
      result.success(resultMap);
    } catch (err) {
      const errorMsg = (err as Error).message ?? 'Unknown error';
      hilog.error(LOG_DOMAIN, LOG_TAG, 'handlePaste error: %{public}s', errorMsg);
      result.error("PASTE_ERROR", errorMsg, null);
    }
  }

  private handleCopyRichText(call: MethodCall, result: MethodResult): void {
    this.handleCopyRichTextAsync(call, result);
  }

  private async handleCopyRichTextAsync(call: MethodCall, result: MethodResult): Promise<void> {
    try {
      const args = call.args as Map<string, Object>;
      const text = (args.get("text") as Object) as string ?? "";
      const html = args.get("html") as string | null | undefined;
      
      hilog.info(LOG_DOMAIN, LOG_TAG, 'handleCopyRichText args textLength=%{public}d htmlLength=%{public}d',
        text?.length ?? 0, html?.length ?? 0);
      
      if (text === "" && (html === null || html === undefined || html === "")) {
        hilog.error(LOG_DOMAIN, LOG_TAG, 'handleCopyRichText: EMPTY_CONTENT');
        result.error("EMPTY_CONTENT", "Either text or html must be provided", null);
        return;
      }

      // Create pasteData with HTML and text
      // HarmonyOS: use addRecord for multiple types
      let pasteData: pasteboard.PasteData;
      
      if (html !== null && html !== undefined && html !== "") {
        // Create with HTML first
        pasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_HTML, html);
        // Add plain text record
        if (text !== "") {
          pasteData.addRecord(pasteboard.MIMETYPE_TEXT_PLAIN, text);
        }
      } else {
        // Create with plain text only
        pasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      }

      hilog.info(LOG_DOMAIN, LOG_TAG, 'handleCopyRichText setData start hasHtml=%{public}s',
        html !== null && html !== undefined && html !== "" ? 'true' : 'false');
      await this.systemPasteboard.setData(pasteData);

      hilog.info(LOG_DOMAIN, LOG_TAG, 'handleCopyRichText success textLength=%{public}d htmlLength=%{public}d',
        text?.length ?? 0, html?.length ?? 0);
      result.success(true);
    } catch (err) {
      const errorMsg = (err as Error).message ?? 'Unknown error';
      hilog.error(LOG_DOMAIN, LOG_TAG, 'handleCopyRichText error: %{public}s', errorMsg);
      result.error("COPY_RICH_ERROR", errorMsg, null);
    }
  }

  private handlePasteRichText(call: MethodCall, result: MethodResult): void {
    this.handlePasteRichTextAsync(call, result);
  }

  private async handlePasteRichTextAsync(call: MethodCall, result: MethodResult): Promise<void> {
    try {
      hilog.info(LOG_DOMAIN, LOG_TAG, 'handlePasteRichText getData start');
      const hasPermission = await this.ensureReadPasteboardPermission('handlePasteRichText');
      if (!hasPermission) {
        hilog.error(LOG_DOMAIN, LOG_TAG, 'handlePasteRichText permission denied');
        result.error('PERMISSION_DENIED', 'READ_PASTEBOARD permission denied', null);
        return;
      }
      
      const pasteData = await this.systemPasteboard.getData();
      
      // Extract text
      const text = pasteData.getPrimaryText() ?? "";
      
      // Extract HTML (try to get from data)
      let html: string | null = null;
      try {
        html = pasteData.getPrimaryHtml();
      } catch (e) {
        hilog.info(LOG_DOMAIN, LOG_TAG, 'handlePasteRichText html missing');
        html = null;
      }
      
      const imageBytes = await this.extractImageBytesFromPasteData(pasteData, 'handlePasteRichText');
      
      const timestamp = Date.now();
      
      hilog.info(LOG_DOMAIN, LOG_TAG, 'handlePasteRichText result textLength=%{public}d hasHtml=%{public}s imageBytes=%{public}d',
        text?.length ?? 0, html !== null ? 'true' : 'false', imageBytes?.length ?? 0);
      
      const resultMap = new Map<string, Object>();
      resultMap.set("text", text);
      if (html !== null) {
        resultMap.set("html", html);
      }
      if (imageBytes !== null) {
        resultMap.set("imageBytes", imageBytes);
      }
      resultMap.set("timestamp", timestamp);
      
      result.success(resultMap);
    } catch (err) {
      const errorMsg = (err as Error).message ?? 'Unknown error';
      hilog.error(LOG_DOMAIN, LOG_TAG, 'handlePasteRichText error: %{public}s', errorMsg);
      result.error("PASTE_RICH_ERROR", errorMsg, null);
    }
  }

  private handleCopyMultiple(call: MethodCall, result: MethodResult): void {
    this.handleCopyMultipleAsync(call, result);
  }

  private async handleCopyMultipleAsync(call: MethodCall, result: MethodResult): Promise<void> {
    try {
      const args = call.args as Map<string, Object>;
      const formats = args.get("formats") as Map<string, Object>;
      
      hilog.info(LOG_DOMAIN, LOG_TAG, 'handleCopyMultiple args formatsSize=%{public}d', formats?.size ?? 0);
      
      if (formats === null || formats === undefined || formats.size === 0) {
        hilog.error(LOG_DOMAIN, LOG_TAG, 'handleCopyMultiple: EMPTY_FORMATS');
        result.error("EMPTY_FORMATS", "At least one format must be provided", null);
        return;
      }

      const text = (formats.get("text/plain") as Object) as string ?? "";
      const html = formats.get("text/html") as string | null | undefined;
      const imageBytesRaw = formats.get("image/png");
      hilog.info(LOG_DOMAIN, LOG_TAG,
        'handleCopyMultiple parsed textLength=%{public}d htmlLength=%{public}d hasImage=%{public}s',
        text?.length ?? 0, html?.length ?? 0, imageBytesRaw !== null && imageBytesRaw !== undefined ? 'true' : 'false');
      
      // Handle image first (highest priority)
      if (imageBytesRaw !== null && imageBytesRaw !== undefined) {
        try {
          const imageBytes = this.toListToUint8Array(imageBytesRaw);
          if (imageBytes !== null && imageBytes.length > 0) {
            hilog.info(LOG_DOMAIN, LOG_TAG, 'handleCopyMultiple image branch bytesLength=%{public}d', imageBytes.length);
            const pixelMap = await this.decodePngToPixelMap(imageBytes);
            if (pixelMap !== null) {
              const pasteData = pasteboard.createData(pasteboard.MIMETYPE_PIXELMAP, pixelMap);
              pasteData.addRecord(IMAGE_PNG_MIME_TYPE, this.uint8ArrayToArrayBuffer(imageBytes));
              // Add text if present
              if (text !== "") {
                pasteData.addRecord(pasteboard.MIMETYPE_TEXT_PLAIN, text);
              }
              hilog.info(LOG_DOMAIN, LOG_TAG, 'handleCopyMultiple setData start imageBranch');
              await this.systemPasteboard.setData(pasteData);
              hilog.info(LOG_DOMAIN, LOG_TAG, 'handleCopyMultiple success imageBranch');
              result.success(true);
              return;
            }
          }
        } catch (e) {
          hilog.warn(LOG_DOMAIN, LOG_TAG, 'Image copy failed, falling back to text/html');
        }
      }

      // Fallback to text/html
      let pasteData: pasteboard.PasteData;
      if (html !== null && html !== undefined && html !== "") {
        pasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_HTML, html);
        if (text !== "") {
          pasteData.addRecord(pasteboard.MIMETYPE_TEXT_PLAIN, text);
        }
      } else if (text !== "") {
        pasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      } else {
        hilog.error(LOG_DOMAIN, LOG_TAG, 'handleCopyMultiple: no valid content');
        result.error("EMPTY_FORMATS", "No valid content to copy", null);
        return;
      }

      hilog.info(LOG_DOMAIN, LOG_TAG, 'handleCopyMultiple setData start textHtmlBranch');
      await this.systemPasteboard.setData(pasteData);
      hilog.info(LOG_DOMAIN, LOG_TAG, 'handleCopyMultiple success textHtmlBranch');
      result.success(true);
    } catch (err) {
      const errorMsg = (err as Error).message ?? 'Unknown error';
      hilog.error(LOG_DOMAIN, LOG_TAG, 'handleCopyMultiple error: %{public}s', errorMsg);
      result.error("COPY_MULTIPLE_ERROR", errorMsg, null);
    }
  }

  private handleCopyImage(call: MethodCall, result: MethodResult): void {
    this.handleCopyImageAsync(call, result);
  }

  private async handleCopyImageAsync(call: MethodCall, result: MethodResult): Promise<void> {
    try {
      const args = call.args as Map<string, Object>;
      const imageBytesRaw = args.get("imageBytes");
      
      hilog.info(LOG_DOMAIN, LOG_TAG, 'handleCopyImage args hasImageBytes=%{public}s',
        imageBytesRaw !== null && imageBytesRaw !== undefined ? 'true' : 'false');
      
      if (imageBytesRaw === null || imageBytesRaw === undefined) {
        hilog.error(LOG_DOMAIN, LOG_TAG, 'handleCopyImage: EMPTY_IMAGE');
        result.error("EMPTY_IMAGE", "Image bytes cannot be empty", null);
        return;
      }

      const imageBytes = this.toListToUint8Array(imageBytesRaw);
      if (imageBytes === null || imageBytes.length === 0) {
        hilog.error(LOG_DOMAIN, LOG_TAG, 'handleCopyImage: EMPTY_IMAGE after conversion');
        result.error("EMPTY_IMAGE", "Image bytes cannot be empty", null);
        return;
      }

      hilog.info(LOG_DOMAIN, LOG_TAG, 'handleCopyImage converted bytesLength=%{public}d', imageBytes.length);

      const pixelMap = await this.decodePngToPixelMap(imageBytes);
      if (pixelMap === null) {
        hilog.error(LOG_DOMAIN, LOG_TAG, 'handleCopyImage: failed to decode PNG');
        result.error("INVALID_IMAGE", "Failed to decode image", null);
        return;
      }

      const pasteData = pasteboard.createData(pasteboard.MIMETYPE_PIXELMAP, pixelMap);
      pasteData.addRecord(IMAGE_PNG_MIME_TYPE, this.uint8ArrayToArrayBuffer(imageBytes));
      hilog.info(LOG_DOMAIN, LOG_TAG, 'handleCopyImage setData start mime=%{public}s', pasteboard.MIMETYPE_PIXELMAP);
      await this.systemPasteboard.setData(pasteData);

      hilog.info(LOG_DOMAIN, LOG_TAG, 'handleCopyImage success bytesLength=%{public}d', imageBytes.length);
      result.success(true);
    } catch (err) {
      const errorMsg = (err as Error).message ?? 'Unknown error';
      hilog.error(LOG_DOMAIN, LOG_TAG, 'handleCopyImage error: %{public}s', errorMsg);
      result.error("COPY_IMAGE_ERROR", errorMsg, null);
    }
  }

  private handlePasteImage(call: MethodCall, result: MethodResult): void {
    this.handlePasteImageAsync(call, result);
  }

  private async handlePasteImageAsync(call: MethodCall, result: MethodResult): Promise<void> {
    try {
      hilog.info(LOG_DOMAIN, LOG_TAG, 'handlePasteImage getData start');
      const hasPermission = await this.ensureReadPasteboardPermission('handlePasteImage');
      if (!hasPermission) {
        hilog.error(LOG_DOMAIN, LOG_TAG, 'handlePasteImage permission denied');
        const resultMap = new Map<string, Object>();
        result.success(resultMap);
        return;
      }
      
      const pasteData = await this.systemPasteboard.getData();
      const imageBytes = await this.extractImageBytesFromPasteData(pasteData, 'handlePasteImage');

      const resultMap = new Map<string, Object>();
      if (imageBytes !== null) {
        resultMap.set("imageBytes", imageBytes);
      }
      
      hilog.info(LOG_DOMAIN, LOG_TAG, 'handlePasteImage result imageBytes=%{public}d', imageBytes?.length ?? 0);
      
      result.success(resultMap);
    } catch (err) {
      hilog.error(LOG_DOMAIN, LOG_TAG, 'handlePasteImage failed returning empty error=%{public}s',
        (err as Error).message ?? 'Unknown error');
      const resultMap = new Map<string, Object>();
      result.success(resultMap);
    }
  }

  private handleGetContentType(call: MethodCall, result: MethodResult): void {
    // Don't access clipboard automatically to avoid permission prompts
    // Similar to iOS/Android behavior
    hilog.info(LOG_DOMAIN, LOG_TAG, 'handleGetContentType returning unknown avoidAutoClipboardAccess');
    result.success("unknown");
  }

  private handleHasData(call: MethodCall, result: MethodResult): void {
    // Don't access clipboard automatically to avoid permission prompts
    // Similar to iOS/Android behavior
    hilog.info(LOG_DOMAIN, LOG_TAG, 'handleHasData returning false avoidAutoClipboardAccess');
    result.success(false);
  }

  private handleGetDataSize(call: MethodCall, result: MethodResult): void {
    // Don't access clipboard automatically to avoid permission prompts
    // Similar to iOS/Android behavior
    hilog.info(LOG_DOMAIN, LOG_TAG, 'handleGetDataSize returning 0 avoidAutoClipboardAccess');
    result.success(0);
  }

  private handleClear(call: MethodCall, result: MethodResult): void {
    this.handleClearAsync(call, result);
  }

  private async handleClearAsync(call: MethodCall, result: MethodResult): Promise<void> {
    try {
      hilog.info(LOG_DOMAIN, LOG_TAG, 'handleClear clearData start');
      await this.systemPasteboard.clearData();
      hilog.info(LOG_DOMAIN, LOG_TAG, 'handleClear success');
      result.success(true);
    } catch (err) {
      const errorMsg = (err as Error).message ?? 'Unknown error';
      hilog.error(LOG_DOMAIN, LOG_TAG, 'handleClear error: %{public}s', errorMsg);
      result.error("CLEAR_ERROR", errorMsg, null);
    }
  }

  private handleStartMonitoring(result: MethodResult): void {
    hilog.info(LOG_DOMAIN, LOG_TAG, 'handleStartMonitoring called');
    this.startMonitoringInternal();
    result.success(true);
  }

  private handleStopMonitoring(result: MethodResult): void {
    hilog.info(LOG_DOMAIN, LOG_TAG, 'handleStopMonitoring called');
    this.stopMonitoringInternal();
    result.success(true);
  }

  // ==================== Monitoring ====================

  private startMonitoringInternal(): void {
    if (this.updateCallback !== null) {
      hilog.info(LOG_DOMAIN, LOG_TAG, 'Monitoring already active');
      return;
    }
    
    hilog.info(LOG_DOMAIN, LOG_TAG, 'Starting clipboard monitoring');
    
    this.updateCallback = () => {
      this.sendClipboardChangeEvent();
    };
    
    try {
      this.systemPasteboard.on('update', this.updateCallback);
      hilog.info(LOG_DOMAIN, LOG_TAG, 'Clipboard listener registered');
    } catch (err) {
      hilog.error(LOG_DOMAIN, LOG_TAG, 'Failed to register clipboard listener: %{public}s', 
        (err as Error).message ?? 'Unknown error');
      this.updateCallback = null;
    }
  }

  private stopMonitoringInternal(): void {
    if (this.updateCallback === null) {
      hilog.info(LOG_DOMAIN, LOG_TAG, 'Monitoring not active');
      return;
    }
    
    hilog.info(LOG_DOMAIN, LOG_TAG, 'Stopping clipboard monitoring');
    
    try {
      this.systemPasteboard.off('update', this.updateCallback);
      hilog.info(LOG_DOMAIN, LOG_TAG, 'Clipboard listener removed');
    } catch (err) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, 'Failed to remove clipboard listener: %{public}s',
        (err as Error).message ?? 'Unknown error');
    }
    
    this.updateCallback = null;
  }

  private sendClipboardChangeEvent(): void {
    this.sendClipboardChangeEventAsync();
  }

  private async sendClipboardChangeEventAsync(): Promise<void> {
    if (this.eventSink === null) {
      hilog.info(LOG_DOMAIN, LOG_TAG, 'sendClipboardChangeEvent skipped eventSink=null');
      return;
    }

    try {
      hilog.info(LOG_DOMAIN, LOG_TAG, 'sendClipboardChangeEvent getData start');
      
      const pasteData = await this.systemPasteboard.getData();
      
      const text = pasteData.getPrimaryText() ?? "";
      
      let html: string | null = null;
      try {
        html = pasteData.getPrimaryHtml();
      } catch (e) {
        html = null;
      }

      const timestamp = Date.now();

      const eventMap = new Map<string, Object>();
      eventMap.set("text", text);
      if (html !== null) {
        eventMap.set("html", html);
      }
      eventMap.set("timestamp", timestamp);

      hilog.info(LOG_DOMAIN, LOG_TAG, 'sendClipboardChangeEvent success textLength=%{public}d hasHtml=%{public}s',
        text?.length ?? 0, html !== null ? 'true' : 'false');
      
      this.eventSink.success(eventMap);
    } catch (err) {
      hilog.error(LOG_DOMAIN, LOG_TAG, 'Failed to send clipboard event: %{public}s',
        (err as Error).message ?? 'Unknown error');
      // Don't send error to sink - this could break the stream
    }
  }

  // ==================== Image Helpers ====================

  private async ensureReadPasteboardPermission(logPrefix: string): Promise<boolean> {
    try {
      const atManager: abilityAccessCtrl.AtManager = abilityAccessCtrl.createAtManager();
      const permissions: Array<Permissions> = [READ_PASTEBOARD_PERMISSION];
      hilog.info(LOG_DOMAIN, LOG_TAG, '%{public}s request READ_PASTEBOARD start', logPrefix);
      const permissionResult: PermissionRequestResult = await atManager.requestPermissionsFromUser(
        FlutterManager.getInstance().getUIAbility().context,
        permissions
      );
      const authResult: number = permissionResult.authResults[0];
      hilog.info(LOG_DOMAIN, LOG_TAG, '%{public}s READ_PASTEBOARD authResult=%{public}d', logPrefix, authResult);
      return authResult === 0;
    } catch (e) {
      hilog.error(LOG_DOMAIN, LOG_TAG, '%{public}s request READ_PASTEBOARD error: %{public}s',
        logPrefix, (e as Error).message ?? 'Unknown error');
      return false;
    }
  }

  private async extractImageBytesFromPasteData(
    pasteData: pasteboard.PasteData,
    logPrefix: string
  ): Promise<Uint8Array | null> {
    let recordCount = 0;

    try {
      const mimeTypes = pasteData.getMimeTypes();
      hilog.info(LOG_DOMAIN, LOG_TAG, '%{public}s pasteData mimeTypes=%{public}s', logPrefix, mimeTypes.join(','));
    } catch (e) {
      hilog.info(LOG_DOMAIN, LOG_TAG, '%{public}s pasteData mimeTypes unavailable', logPrefix);
    }

    try {
      const primaryMimeType = pasteData.getPrimaryMimeType();
      hilog.info(LOG_DOMAIN, LOG_TAG, '%{public}s pasteData primaryMime=%{public}s', logPrefix, primaryMimeType);
    } catch (e) {
      hilog.info(LOG_DOMAIN, LOG_TAG, '%{public}s pasteData primaryMime unavailable', logPrefix);
    }

    try {
      recordCount = pasteData.getRecordCount();
      hilog.info(LOG_DOMAIN, LOG_TAG, '%{public}s pasteData recordCount=%{public}d', logPrefix, recordCount);
    } catch (e) {
      hilog.info(LOG_DOMAIN, LOG_TAG, '%{public}s pasteData recordCount unavailable', logPrefix);
      recordCount = 0;
    }

    try {
      hilog.info(LOG_DOMAIN, LOG_TAG, '%{public}s getPrimaryPixelMap start', logPrefix);
      const primaryPixelMap = pasteData.getPrimaryPixelMap();
      if (primaryPixelMap !== null && primaryPixelMap !== undefined) {
        hilog.info(LOG_DOMAIN, LOG_TAG, '%{public}s primary pixelMap read success', logPrefix);
        return await this.encodePixelMapToPng(primaryPixelMap);
      }
      hilog.info(LOG_DOMAIN, LOG_TAG, '%{public}s primary pixelMap empty', logPrefix);
    } catch (e) {
      hilog.info(LOG_DOMAIN, LOG_TAG, '%{public}s primary pixelMap unavailable', logPrefix);
    }

    try {
      for (let i = 0; i < recordCount; i++) {
        const record = pasteData.getRecord(i);
        hilog.info(LOG_DOMAIN, LOG_TAG,
          '%{public}s record index=%{public}d mime=%{public}s plainLength=%{public}d htmlLength=%{public}d',
          logPrefix, i, record.mimeType, record.plainText?.length ?? 0, record.htmlText?.length ?? 0);

        if (record.mimeType === IMAGE_PNG_MIME_TYPE) {
          const pngValue = await record.getData(IMAGE_PNG_MIME_TYPE);
          if (pngValue instanceof ArrayBuffer) {
            const pngBytes = new Uint8Array(pngValue);
            hilog.info(LOG_DOMAIN, LOG_TAG,
              '%{public}s record image/png read success index=%{public}d bytesLength=%{public}d',
              logPrefix, i, pngBytes.length);
            return pngBytes;
          }
          hilog.info(LOG_DOMAIN, LOG_TAG, '%{public}s record image/png value not ArrayBuffer index=%{public}d',
            logPrefix, i);
        }

        if (record.mimeType === pasteboard.MIMETYPE_PIXELMAP) {
          const recordPixelMap = record.pixelMap;
          if (recordPixelMap !== null && recordPixelMap !== undefined) {
            hilog.info(LOG_DOMAIN, LOG_TAG, '%{public}s record pixelMap read success index=%{public}d', logPrefix, i);
            return await this.encodePixelMapToPng(recordPixelMap);
          }
          hilog.info(LOG_DOMAIN, LOG_TAG, '%{public}s record pixelMap empty index=%{public}d', logPrefix, i);
        }
      }
    } catch (e) {
      hilog.info(LOG_DOMAIN, LOG_TAG, '%{public}s record scan failed', logPrefix);
    }

    return null;
  }

  private uint8ArrayToArrayBuffer(bytes: Uint8Array): ArrayBuffer {
    const buffer = new ArrayBuffer(bytes.length);
    const target = new Uint8Array(buffer);
    for (let i = 0; i < bytes.length; i++) {
      target[i] = bytes[i];
    }
    return buffer;
  }

  private toListToUint8Array(data: Object): Uint8Array {
    if (data instanceof Uint8Array) {
      return data;
    }

    if (data instanceof ArrayBuffer) {
      return new Uint8Array(data);
    }
    
    if (Array.isArray(data)) {
      const arr = data as Array<Object>;
      const result = new Uint8Array(arr.length);
      for (let i = 0; i < arr.length; i++) {
        const val = arr[i];
        if (typeof val === 'number') {
          result[i] = val & 0xFF;
        } else {
          result[i] = 0;
        }
      }
      return result;
    }
    
    return new Uint8Array(0);
  }

  private async decodePngToPixelMap(pngBytes: Uint8Array): Promise<image.PixelMap | null> {
    try {
      hilog.info(LOG_DOMAIN, LOG_TAG, 'decodePngToPixelMap start bytesLength=%{public}d', pngBytes.length);
      
      const imageBuffer = pngBytes.buffer as ArrayBuffer;
      const imageSource = image.createImageSource(imageBuffer) as image.ImageSource | undefined;
      if (imageSource === undefined) {
        hilog.error(LOG_DOMAIN, LOG_TAG, 'decodePngToPixelMap imageSource undefined');
        return null;
      }
      const pixelMap = await imageSource.createPixelMap();
      await imageSource.release();

      hilog.info(LOG_DOMAIN, LOG_TAG, 'decodePngToPixelMap success');
      return pixelMap;
    } catch (err) {
      hilog.error(LOG_DOMAIN, LOG_TAG, 'decodePngToPixelMap error: %{public}s',
        (err as Error).message ?? 'Unknown error');
      return null;
    }
  }

  private async encodePixelMapToPng(pixelMap: image.PixelMap): Promise<Uint8Array | null> {
    try {
      hilog.info(LOG_DOMAIN, LOG_TAG, 'encodePixelMapToPng start');
      
      const packer = image.createImagePacker();
      const packOpts: image.PackingOption = {
        format: 'image/png',
        quality: 100
      };
      
      const packedData: ArrayBuffer = await packer.packing(pixelMap, packOpts);
      packer.release();
      
      // Convert ArrayBuffer to Uint8Array
      const result = new Uint8Array(packedData);
      
      hilog.info(LOG_DOMAIN, LOG_TAG, 'encodePixelMapToPng success bytesLength=%{public}d', result.length);
      
      return result;
    } catch (err) {
      hilog.error(LOG_DOMAIN, LOG_TAG, 'encodePixelMapToPng error: %{public}s',
        (err as Error).message ?? 'Unknown error');
      return null;
    }
  }
}
