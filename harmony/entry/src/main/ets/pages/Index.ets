// SPDX-License-Identifier: CC-BY-4.0

import { common, Want } from '@kit.AbilityKit';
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
      this.edit(url, 'Shared text loaded for editing. Nothing was opened.');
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
    if (preview.removedCount > 0 && inspectUrl(preview.cleanUrl).passesFormatCheck) {
      this.edit(preview.cleanUrl, 'Removed ' + preview.removedCount + ' known tracking parameter(s).');
      this.undoValue = original;
    }
  }

  private requestOpen(url: string): void {
    const check: UrlInspection = inspectUrl(url);
    const origin: string = this.checkedBrowserOrigin(url, check);
    if (!origin) {
      this.status = 'This link did not pass the HTTP(S) format and system parser checks.';
      return;
    }
    this.getUIContext().showAlertDialog({
      title: 'Open in the default browser?',
      message: 'Destination: ' + origin +
        '\n\nThis sends the entire URL, including any query and fragment, to the device’s default browser.',
      primaryButton: { value: 'Cancel', action: () => {} },
      secondaryButton: { value: 'Open in browser', action: () => { this.openInBrowser(url); } }
    });
  }

  private checkedBrowserOrigin(raw: string, check: UrlInspection): string {
    if (!check.passesFormatCheck) {
      return '';
    }
    const origin: string = check.scheme + '://' + check.host + (check.port ? ':' + check.port : '');
    // Ask the native parser as a second check, without handing off its normalized URL.
    try {
      const parsed: platformUrl.URL = platformUrl.URL.parseURL(raw);
      const authority: platformUrl.URL = platformUrl.URL.parseURL(origin);
      const sameOrigin: boolean = parsed.protocol.toLowerCase() === check.scheme.toLowerCase() + ':' &&
        parsed.hostname.length > 0 && parsed.hostname.toLowerCase() === authority.hostname.toLowerCase() &&
        parsed.port === authority.port && parsed.username === '' && parsed.password === '';
      return sameOrigin ? origin : '';
    } catch (_error) {
      return '';
    }
  }

  private async openInBrowser(url: string): Promise<void> {
    // This method is reached only by the confirmation button. Recheck the exact snapshot.
    if (!this.checkedBrowserOrigin(url, inspectUrl(url))) {
      this.status = 'The URL did not pass the opening checks. It was not sent.';
      return;
    }
    const context: common.UIAbilityContext | undefined =
      this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (context === undefined) {
      this.status = 'The default browser is unavailable. You can still copy the link.';
      return;
    }
    try {
      // HarmonyOS's documented default-browser route; no bundle or app-link fallback.
      const want: Want = {
        action: 'ohos.want.action.viewData',
        entities: ['entity.system.browsable'],
        uri: url
      };
      await context.startAbility(want);
    } catch (_error) {
      this.status = 'The system could not open the default browser. You can still copy the link.';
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
          Text('Share not loaded. Send one HTTP(S) link in a supported format; files and extra text are not read.')
            .fontSize(16)
          Button('Dismiss').constraintSize({ minHeight: 48 }).onClick(() => { this.pendingShare = ''; })
        } else {
          Text('Shared text matches the supported link format. Importing it replaces the editor ' +
            'without opening or verifying the address.')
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
          Button('Open in browser').enabled(this.result.passesFormatCheck).constraintSize({ minHeight: 48 })
            .margin({ bottom: 8 })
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
        Button('Open original project in browser').constraintSize({ minHeight: 48 })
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
