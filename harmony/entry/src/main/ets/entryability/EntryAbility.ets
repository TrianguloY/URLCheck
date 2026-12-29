// SPDX-License-Identifier: CC-BY-4.0

import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { systemShare } from '@kit.ShareKit';
import { SHARE_KEY, UNSUPPORTED_SHARE } from '../model/ShareRequest';
import { sharedUrl } from '../model/UrlInspector';

const DOMAIN = 0x0000;
const SHARE_ACTION: string = 'ohos.want.action.sendData';

export default class EntryAbility extends UIAbility {
  private shareGeneration: number = 0;

  onCreate(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    this.readShare(want);
  }

  onNewWant(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    this.readShare(want);
  }

  private async readShare(want: Want): Promise<void> {
    if (want.action !== SHARE_ACTION) {
      return;
    }
    const generation: number = ++this.shareGeneration;
    let incoming: string = '';
    try {
      const share: systemShare.SharedData = await systemShare.getSharedData(want);
      const records: systemShare.SharedRecord[] = share.getRecords();
      if (records.length === 1) {
        const record: systemShare.SharedRecord = records[0];
        // “file” in the share skill is reserved. Do not open file URIs or extract attachments.
        if (record.utd === 'general.hyperlink') {
          incoming = sharedUrl(record.uri ?? '') || sharedUrl(record.content ?? '');
        } else if (record.utd === 'general.plain-text' || record.utd === 'general.text') {
          incoming = sharedUrl(record.content ?? '');
        }
      }
    } catch (_error) {
      // Use a generic UI explanation; never log clipboard or share content.
    }
    if (generation === this.shareGeneration) {
      AppStorage.setOrCreate(SHARE_KEY, incoming || UNSUPPORTED_SHARE);
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'URLCheck', 'Could not load the editor. Code: %{public}d', err.code);
      }
    });
  }
}
