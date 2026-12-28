/**
 * 语音输入（speech input）：用 Core Speech Kit 的本地离线语音识别（zh-CN）把麦克风语音转成文字，
 * 识别过程中的中间结果与最终结果通过回调返回，不依赖主机端能力。
 */

import { speechRecognizer } from '@kit.CoreSpeechKit';

export interface SpeechCallbacks {
  onPartial: (text: string) => void;
  onFinal: (text: string) => void;
  onDone: () => void;
  onError: (message: string) => void;
}

const SPEECH_LANGUAGE = 'zh-CN';
const SPEECH_OFFLINE_MODE = 1;

export class SpeechInput {
  private engine: speechRecognizer.SpeechRecognitionEngine | null = null;
  private sessionId: string = '';
  private active: boolean = false;
  private callbacks: SpeechCallbacks | null = null;

  private readonly listener: speechRecognizer.RecognitionListener = {
    onStart: (_sessionId: string, _eventMessage: string): void => {
    },
    onEvent: (_sessionId: string, _eventCode: number, _eventMessage: string): void => {
    },
    onResult: (_sessionId: string, result: speechRecognizer.SpeechRecognitionResult): void => {
      const cb = this.callbacks;
      if (cb === null) {
        return;
      }
      if (result.isFinal) {
        cb.onFinal(result.result);
      } else if (result.result.length > 0) {
        cb.onPartial(result.result);
      }
    },
    onComplete: (_sessionId: string, _eventMessage: string): void => {
      this.active = false;
      const cb = this.callbacks;
      if (cb !== null) {
        cb.onDone();
      }
    },
    onError: (_sessionId: string, errorCode: number, errorMessage: string): void => {
      this.active = false;
      const cb = this.callbacks;
      if (cb !== null) {
        cb.onError(errorMessage + '（错误码 ' + errorCode.toString() + '）');
      }
    }
  };

  /** 开始一次识别；引擎首次用时创建并缓存，创建或启动失败抛出异常由调用方提示。 */
  async start(callbacks: SpeechCallbacks): Promise<void> {
    this.callbacks = callbacks;
    if (this.engine === null) {
      const engine = await speechRecognizer.createEngine({
        language: SPEECH_LANGUAGE,
        online: SPEECH_OFFLINE_MODE
      });
      engine.setListener(this.listener);
      this.engine = engine;
    }
    this.sessionId = 'orca_' + Date.now().toString();
    this.active = true;
    this.engine.startListening({
      sessionId: this.sessionId,
      audioInfo: {
        audioType: 'pcm',
        sampleRate: 16000,
        soundChannel: 1,
        sampleBit: 16
      }
    });
  }

  /** 结束收音并等待最终结果。 */
  stop(): void {
    const engine = this.engine;
    if (engine !== null && this.active && this.sessionId.length > 0) {
      this.active = false;
      try {
        engine.finish(this.sessionId);
      } catch (error) {
      }
    }
  }

  /** 取消当前识别并释放引擎。 */
  dispose(): void {
    const engine = this.engine;
    this.engine = null;
    this.active = false;
    this.callbacks = null;
    if (engine !== null) {
      try {
        if (this.sessionId.length > 0) {
          engine.cancel(this.sessionId);
        }
        engine.shutdown();
      } catch (error) {
      }
    }
  }
}
