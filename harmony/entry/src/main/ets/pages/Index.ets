// SPDX-License-Identifier: CC-BY-4.0

import { common } from '@kit.AbilityKit';
import { url as platformUrl } from '@kit.ArkTS';
import { pasteboard } from '@kit.BasicServicesKit';
import { SHARE_KEY, UNSUPPORTED_SHARE } from '../model/ShareRequest';
import { inspectUrl, MAX_URL_LENGTH, sharedUrl, UrlInspection } from '../model/UrlInspector';

const UPSTREAM: string = 'https://github.com/TrianguloY/URLCheck';

@Entry
@Component
struct Index {
  @StorageLink(SHARE_KEY) pendingShare: string = '';
  @State value: string = '';
  @State result: UrlInspection = new UrlInspection();
  @State status: string = '';
  @State undoValue: string = '';
  private editRevision: number = 0;

  private edit(value: string, message: string = ''): void {
    this.editRevision++;
    this.undoValue = '';
    this.value = value;
    this.result = inspectUrl(value);
    this.status = message;
  }

  private acceptShare(): void {
    const url: string = this.pendingShare;
    this.pendingShare = '';
    if (url.length > 0 && url !== UNSUPPORTED_SHARE) {
      this.edit(url, 'Shared link loaded. Nothing was opened.');
    }
  }

  private async paste(): Promise<void> {
    const revision: number = this.editRevision;
    try {
      const data: pasteboard.PasteData = await pasteboard.getSystemPasteboard().getData();
      const text: string = data.getPrimaryText() || sharedUrl(data.getPrimaryUri() || '');
      if (revision !== this.editRevision) {
        return;
      }
      if (!text) {
        this.status = 'The clipboard has no plain text or HTTP(S) link.';
      } else if (text.length > MAX_URL_LENGTH) {
        this.status = 'Clipboard text exceeded the limit. The editor was not changed.';
      } else {
        this.edit(sharedUrl(text) || text, 'Pasted from the system clipboard.');
      }
    } catch (_error) {
      this.status = 'Could not read the clipboard. Try the editor’s system Paste command.';
    }
  }

  private async copy(): Promise<void> {
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.value);
      const properties: pasteboard.PasteDataProperty = data.getProperty();
      properties.shareOption = pasteboard.ShareOption.LOCALDEVICE;
      data.setProperty(properties);
      await pasteboard.getSystemPasteboard().setData(data);
      this.status = 'Copied to this device’s clipboard.';
    } catch (_error) {
      this.status = 'Could not write to the system clipboard.';
    }
  }

  private applyCleanup(): void {
    const original: string = this.value;
    const preview: UrlInspection = inspectUrl(original);
    if (preview.removedCount > 0 && inspectUrl(preview.cleanUrl).canOpen) {
      this.edit(preview.cleanUrl, 'Removed ' + preview.removedCount + ' known tracking parameter(s).');
      this.undoValue = original;
    }
  }

  private requestOpen(url: string): void {
    const check: UrlInspection = inspectUrl(url);
    if (!this.canHandOff(url, check)) {
      this.status = 'Only a validated HTTP or HTTPS link can be opened.';
      return;
    }
    const origin: string = check.scheme + '://' + check.host + (check.port ? ':' + check.port : '');
    this.getUIContext().showAlertDialog({
      title: 'Open outside URLCheck?',
      message: 'Hand this link to the system’s web-link handler?\n\n' + origin,
      primaryButton: { value: 'Cancel', action: () => {} },
      secondaryButton: { value: 'Open link', action: () => { this.openExternal(url); } }
    });
  }

  private canHandOff(raw: string, check: UrlInspection): boolean {
    if (!check.canOpen) {
      return false;
    }
    // Ask the native parser as a second check, without handing off its normalized URL.
    try {
      const parsed: platformUrl.URL = platformUrl.URL.parseURL(raw);
      const authority: platformUrl.URL = platformUrl.URL.parseURL('https://' + check.host);
      return parsed.protocol.toLowerCase() === check.scheme.toLowerCase() + ':' &&
        parsed.hostname.length > 0 && parsed.hostname.toLowerCase() === authority.hostname.toLowerCase() &&
        parsed.username === '' && parsed.password === '';
    } catch (_error) {
      return false;
    }
  }

  private async openExternal(url: string): Promise<void> {
    // This method is reached only by the confirmation button. Recheck the exact snapshot.
    if (!this.canHandOff(url, inspectUrl(url))) {
      return;
    }
    const context: common.UIAbilityContext | undefined =
      this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (context === undefined) {
      this.status = 'The system web-link handler is unavailable.';
      return;
    }
    try {
      await context.openLink(url, { appLinkingOnly: false });
    } catch (_error) {
      this.status = 'The system could not open this link. You can still copy it.';
    }
  }

  @Builder
  field(label: string, content: string) {
    Text(label).fontSize(14).fontWeight(FontWeight.Medium)
    Text(content).fontSize(16).wordBreak(WordBreak.BREAK_ALL).maxLines(6)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
  }

  @Builder
  shareNotice() {
    if (this.pendingShare.length > 0) {
      Column({ space: 8 }) {
        if (this.pendingShare === UNSUPPORTED_SHARE) {
          Text('Share not loaded. Send one HTTP(S) link as text; files and mixed text are not read.')
            .fontSize(16)
          Button('Dismiss').constraintSize({ minHeight: 48 }).onClick(() => { this.pendingShare = ''; })
        } else {
          Text('A shared link is ready. Importing it replaces the editor but does not open the link.')
            .fontSize(16)
          Flex({ wrap: FlexWrap.Wrap }) {
            Button('Import shared link').constraintSize({ minHeight: 48 }).margin({ right: 8, bottom: 8 })
              .onClick(() => { this.acceptShare(); })
            Button('Dismiss share').constraintSize({ minHeight: 48 }).margin({ bottom: 8 })
              .onClick(() => { this.pendingShare = ''; })
          }
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  details() {
    Column({ space: 7 }) {
      Text('URL components').fontSize(21).fontWeight(FontWeight.Bold)
      this.field('Scheme', this.result.scheme || '(none)')
      this.field('Host', this.result.host || '(not available)')
      this.field('Port', this.result.port || '(not specified)')
      this.field('Path', this.result.path || '(empty)')
      this.field('Query (raw)', this.result.hasQuery ? this.result.query || '(empty query)' : '(not present)')
      this.field('Fragment (raw)', this.result.hasFragment ? this.result.fragment || '(empty fragment)' : '(not present)')
      Text('Long values are shortened in this view. The editor keeps the full text.').fontSize(13)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Scroll() {
      Column({ space: 16 }) {
        Text('URLCheck').fontSize(30).fontWeight(FontWeight.Bold)
        Text('Unofficial HarmonyOS port · Inspects links on this device and never opens them automatically.')
          .fontSize(16)
        this.shareNotice()
        Text('URL editor').fontSize(21).fontWeight(FontWeight.Bold)
        TextArea({ placeholder: 'Enter an absolute HTTP or HTTPS URL', text: this.value })
          .accessibilityText('URL editor')
          .type(TextAreaType.URL)
          .maxLength(MAX_URL_LENGTH + 1)
          .width('100%')
          .height(112)
          .onChange((value: string) => {
            if (value !== this.value) {
              this.edit(value);
            }
          })
        Flex({ wrap: FlexWrap.Wrap }) {
          Row() {
            PasteButton({ icon: PasteIconStyle.LINES, text: PasteDescription.PASTE, buttonType: ButtonType.Capsule })
              .constraintSize({ minHeight: 48 })
              .onClick((_event: ClickEvent, result: PasteButtonOnClickResult) => {
                if (result === PasteButtonOnClickResult.SUCCESS) {
                  this.paste();
                } else {
                  this.status = 'Paste authorization was not available. Try the editor’s system Paste command.';
                }
              })
          }.margin({ right: 8, bottom: 8 })
          Button('Copy').enabled(this.value.length > 0 && this.value.length <= MAX_URL_LENGTH)
            .accessibilityText('Copy editor text')
            .constraintSize({ minHeight: 48 }).margin({ right: 8, bottom: 8 }).onClick(() => { this.copy(); })
          Button('Clear').enabled(this.value.length > 0).accessibilityText('Clear editor text')
            .constraintSize({ minHeight: 48 }).margin({ right: 8, bottom: 8 })
            .onClick(() => { this.edit('', 'Editor cleared.'); })
          Button('Open link').enabled(this.result.canOpen).constraintSize({ minHeight: 48 }).margin({ bottom: 8 })
            .onClick(() => { this.requestOpen(this.value); })
        }
        if (this.status.length > 0) {
          Text('Status: ' + this.status).fontSize(16)
        }
        if (this.value.length > 0) {
          if (this.result.warnings.length > 0) {
            Column({ space: 6 }) {
              Text('Check before opening').fontSize(21).fontWeight(FontWeight.Bold)
              ForEach(this.result.warnings, (warning: string) => {
                Text('Warning: ' + warning).fontSize(16)
              }, (warning: string): string => warning)
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }
          this.details()
          Text('Tracking parameters').fontSize(21).fontWeight(FontWeight.Bold)
          Text(this.result.cleanupNote).fontSize(16)
          if (this.result.removedCount > 0) {
            Text('Review the preview. Unknown signature formats may not be recognized.').fontSize(14)
            this.field('Clean URL preview', this.result.cleanUrl)
            Button('Apply cleanup').constraintSize({ minHeight: 48 }).onClick(() => { this.applyCleanup(); })
          }
          if (this.undoValue.length > 0) {
            Button('Undo cleanup').constraintSize({ minHeight: 48 })
              .onClick(() => { this.edit(this.undoValue, 'Restored the original URL.'); })
          }
        }
        Divider()
        Text('About').fontSize(21).fontWeight(FontWeight.Bold)
        Text('Original URLCheck Android app by TrianguloY and contributors. This independent HarmonyOS port is licensed CC BY 4.0 and has a smaller feature set.')
          .fontSize(16)
        Text(UPSTREAM).fontSize(14).wordBreak(WordBreak.BREAK_ALL)
        Button('Open original URLCheck project').constraintSize({ minHeight: 48 })
          .onClick(() => { this.requestOpen(UPSTREAM); })
      }
      .width('100%')
      .constraintSize({ maxWidth: 680 })
      .padding({ left: 20, right: 20, top: 22, bottom: 28 })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .align(Alignment.Top)
  }
}
