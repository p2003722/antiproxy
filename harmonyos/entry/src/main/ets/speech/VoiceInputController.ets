import { abilityAccessCtrl, bundleManager, common, Permissions } from '@kit.AbilityKit';
import { audio } from '@kit.AudioKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { speechRecognizer } from '@kit.CoreSpeechKit';
import { appState } from '../state/AppState';

const VOICE_CHUNK_BYTES = 1280;

/**
 * 微信对讲机级实时流式语音转文字控制器（基于 AudioCapturer + CoreSpeechKit，支持 1280B 分块喂流、7 柱 RMS 波形与上滑取消）
 */
@ObservedV2
export class VoiceInputController {
  @Trace isRecording: boolean = false;
  @Trace isCancellingBySlideUp: boolean = false;
  @Trace liveTranscript: string = '';
  @Trace waveformLevels: number[] = [0.18, 0.18, 0.18, 0.18, 0.18, 0.18, 0.18];
  @Trace errorMessage: string | null = null;

  private asrEngine: speechRecognizer.SpeechRecognitionEngine | null = null;
  private audioCapturer: audio.AudioCapturer | null = null;
  private activePressSessionID: string = '';
  private currentSessionId: string = '';
  private sessionSeq: number = 0;
  private committedText: string = '';
  private pcmBuffer: Uint8Array = new Uint8Array(0);
  private finishWaitResolver: (() => void) | null = null;
  private listenerBound: boolean = false;

  /**
   * 请求麦克风权限并立即启动实时语音采集与流式识别
   */
  async startHoldToTalk(context: common.Context): Promise<void> {
    if (this.isRecording) {
      return;
    }
    this.sessionSeq++;
    const pressID = `press_${this.sessionSeq}_${Date.now()}`;
    this.activePressSessionID = pressID;
    this.errorMessage = null;

    const micGranted = await this.ensureMicrophonePermission(context);
    if (!micGranted) {
      if (this.activePressSessionID === pressID) {
        this.reportError('请在系统设置中开启麦克风权限');
        this.activePressSessionID = '';
      }
      return;
    }
    if (this.activePressSessionID !== pressID) {
      return;
    }

    const engineReady = await this.ensureSpeechEngine();
    if (!engineReady) {
      if (this.activePressSessionID === pressID) {
        this.reportError('当前设备暂不支持系统语音识别');
        this.activePressSessionID = '';
      }
      return;
    }
    if (this.activePressSessionID !== pressID) {
      return;
    }

    await this.stopAudioCapturerOnly();
    this.committedText = '';
    this.liveTranscript = '';
    this.isCancellingBySlideUp = false;
    this.pcmBuffer = new Uint8Array(0);
    this.waveformLevels = [0.18, 0.18, 0.18, 0.18, 0.18, 0.18, 0.18];

    const sessionId = `asr_${this.sessionSeq}_${Date.now()}`;
    this.currentSessionId = sessionId;

    try {
      const audioParam: speechRecognizer.AudioInfo = {
        audioType: 'pcm',
        sampleRate: 16000,
        soundChannel: 1,
        sampleBit: 16
      };
      const extraStart: Record<string, Object> = {
        'recognitionMode': 1,
        'vadBegin': 10000,
        'vadEnd': 10000,
        'maxAudioDuration': 60000
      };
      const startParams: speechRecognizer.StartParams = {
        sessionId: sessionId,
        audioInfo: audioParam,
        extraParams: extraStart
      };
      this.asrEngine!.startListening(startParams);

      const streamInfo: audio.AudioStreamInfo = {
        samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_16000,
        channels: audio.AudioChannel.CHANNEL_1,
        sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
        encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW
      };
      const capturerInfo: audio.AudioCapturerInfo = {
        source: audio.SourceType.SOURCE_TYPE_MIC,
        capturerFlags: 0
      };
      const capturerOptions: audio.AudioCapturerOptions = {
        streamInfo: streamInfo,
        capturerInfo: capturerInfo
      };

      const capturer = await audio.createAudioCapturer(capturerOptions);
      if (this.activePressSessionID !== pressID) {
        try {
          await capturer.release();
        } catch (_) {
          // 忽略
        }
        try {
          this.asrEngine?.cancel(sessionId);
        } catch (_) {
          // 忽略
        }
        return;
      }

      this.audioCapturer = capturer;
      capturer.on('readData', (buffer: ArrayBuffer) => {
        if (!this.isRecording || this.currentSessionId !== sessionId) {
          return;
        }
        this.handleCapturedPCM(sessionId, buffer);
      });

      await capturer.start();
      if (this.activePressSessionID !== pressID) {
        await this.stopAudioCapturerOnly();
        try {
          this.asrEngine?.cancel(sessionId);
        } catch (_) {
          // 忽略
        }
        return;
      }

      this.isRecording = true;
    } catch (e) {
      const err = e as BusinessError;
      await this.stopAudioCapturerOnly();
      try {
        this.asrEngine?.cancel(sessionId);
      } catch (_) {
        // 忽略
      }
      this.reportError(`启动录音失败：${err.message || err.code || '未知异常'}`);
      this.activePressSessionID = '';
    }
  }

  /**
   * 松开手指时结束录音；若 cancelled 为 true 则丢弃文本不发送
   */
  async finishHoldToTalk(cancelled: boolean): Promise<string | null> {
    this.activePressSessionID = '';
    if (!this.isRecording) {
      return null;
    }

    const sessionId = this.currentSessionId;
    this.isRecording = false;
    this.isCancellingBySlideUp = false;
    await this.stopAudioCapturerOnly();

    if (cancelled) {
      try {
        if (sessionId.length > 0) {
          this.asrEngine?.cancel(sessionId);
        }
      } catch (_) {
        // 忽略
      }
      this.resetSessionState();
      return null;
    }

    // 把最后不足 1280 字节的音频尾帧喂入引擎并通知完成识别
    try {
      if (this.asrEngine && sessionId.length > 0) {
        if (this.pcmBuffer.byteLength > 0) {
          this.asrEngine.writeAudio(sessionId, this.pcmBuffer);
          this.pcmBuffer = new Uint8Array(0);
        }
        this.asrEngine.finish(sessionId);
        await this.waitFinishOrTimeout(800);
      }
    } catch (_) {
      // 忽略收尾异常，尽可能保留已识别出的文本
    }

    const captured = this.liveTranscript.trim();
    this.resetSessionState();
    return captured.length > 0 ? captured : null;
  }

  /**
   * 释放音频采集器与识别引擎资源
   */
  release(): void {
    this.activePressSessionID = '';
    this.isRecording = false;
    this.stopAudioCapturerOnly().catch(() => {});
    if (this.asrEngine) {
      try {
        this.asrEngine.shutdown();
      } catch (_) {
        // 忽略
      }
      this.asrEngine = null;
      this.listenerBound = false;
    }
  }

  private resetSessionState(): void {
    this.currentSessionId = '';
    this.committedText = '';
    this.liveTranscript = '';
    this.pcmBuffer = new Uint8Array(0);
    this.waveformLevels = [0.18, 0.18, 0.18, 0.18, 0.18, 0.18, 0.18];
    this.resolvePendingFinish();
  }

  private reportError(msg: string): void {
    this.errorMessage = msg;
    appState.showToast(msg);
  }

  private async ensureMicrophonePermission(context: common.Context): Promise<boolean> {
    try {
      const bundleInfo = bundleManager.getBundleInfoForSelfSync(
        bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION
      );
      const tokenId = bundleInfo.appInfo.accessTokenId;
      const atManager = abilityAccessCtrl.createAtManager();
      const status = atManager.checkAccessTokenSync(tokenId, 'ohos.permission.MICROPHONE');
      if (status === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED) {
        return true;
      }
      const perms: Permissions[] = ['ohos.permission.MICROPHONE'];
      const reqResult = await atManager.requestPermissionsFromUser(context, perms);
      return reqResult.authResults.length > 0 && reqResult.authResults[0] === 0;
    } catch (_) {
      return false;
    }
  }

  private async ensureSpeechEngine(): Promise<boolean> {
    if (this.asrEngine !== null) {
      this.bindListenerIfNeeded();
      return true;
    }
    try {
      const extra: Record<string, Object> = {
        'locate': 'CN',
        'recognizerMode': 'short'
      };
      const params: speechRecognizer.CreateEngineParams = {
        language: 'zh-CN',
        online: 1,
        extraParams: extra
      };
      this.asrEngine = await speechRecognizer.createEngine(params);
      this.listenerBound = false;
      this.bindListenerIfNeeded();
      return true;
    } catch (_) {
      this.asrEngine = null;
      this.listenerBound = false;
      return false;
    }
  }

  private bindListenerIfNeeded(): void {
    if (!this.asrEngine || this.listenerBound) {
      return;
    }
    const listener: speechRecognizer.RecognitionListener = {
      onStart: (_sid: string, _eventMessage: string) => {},
      onEvent: (_sid: string, _eventCode: number, _eventMessage: string) => {},
      onResult: (sid: string, result: speechRecognizer.SpeechRecognitionResult) => {
        if (sid !== this.currentSessionId) {
          return;
        }
        const text = result.result ? result.result : '';
        if (text.length > 0) {
          const nextLive =
            this.committedText.length > 0 && text.startsWith(this.committedText)
              ? text
              : this.committedText + text;
          if (result.isFinal) {
            this.committedText = nextLive;
          }
          this.liveTranscript = nextLive;
        }
        if (result.isLast) {
          this.resolvePendingFinish();
        }
      },
      onComplete: (sid: string, _eventMessage: string) => {
        if (sid === this.currentSessionId) {
          this.resolvePendingFinish();
        }
      },
      onError: (sid: string, _errorCode: number, _errorMessage: string) => {
        if (sid === this.currentSessionId) {
          this.resolvePendingFinish();
        }
      }
    };
    this.asrEngine.setListener(listener);
    this.listenerBound = true;
  }

  private handleCapturedPCM(sessionId: string, buffer: ArrayBuffer): void {
    if (buffer.byteLength === 0) {
      return;
    }
    const incoming = new Uint8Array(buffer);

    // 1. 计算当前音频帧 RMS 并映射为 7 根实时律动柱高度
    const level = VoiceInputController.computeNormalizedLevel(buffer);
    const updated = this.waveformLevels.slice(1);
    updated.push(level);
    this.waveformLevels = updated;

    // 2. 按 1280 字节分块喂给 CoreSpeechKit 识别引擎
    const merged = new Uint8Array(this.pcmBuffer.byteLength + incoming.byteLength);
    merged.set(this.pcmBuffer, 0);
    merged.set(incoming, this.pcmBuffer.byteLength);

    let offset = 0;
    while (offset + VOICE_CHUNK_BYTES <= merged.byteLength) {
      const chunk = merged.slice(offset, offset + VOICE_CHUNK_BYTES);
      try {
        this.asrEngine?.writeAudio(sessionId, chunk);
      } catch (_) {
        // 忽略偶发写入异常
      }
      offset += VOICE_CHUNK_BYTES;
    }
    this.pcmBuffer = offset < merged.byteLength ? merged.slice(offset) : new Uint8Array(0);
  }

  private static computeNormalizedLevel(buffer: ArrayBuffer): number {
    const sampleCount = Math.floor(buffer.byteLength / 2);
    if (sampleCount <= 0) {
      return 0.2;
    }
    const samples = new Int16Array(buffer, 0, sampleCount);
    let sumSquares = 0;
    for (let i = 0; i < sampleCount; i++) {
      const normalizedSample = samples[i] / 32768.0;
      sumSquares += normalizedSample * normalizedSample;
    }
    const rms = Math.sqrt(sumSquares / sampleCount);
    const avgPower = 20.0 * Math.log10(Math.max(rms, 0.00001));
    // 沿用 iOS 分贝映射与提亮曲线，确保讲话时声波明显跃动
    const clamped = Math.max(-46.0, Math.min(-10.0, avgPower));
    const ratio = (clamped + 46.0) / 36.0;
    const boosted = Math.pow(ratio, 0.72);
    return 0.18 + boosted * 0.82;
  }

  private waitFinishOrTimeout(timeoutMs: number): Promise<void> {
    return new Promise<void>((resolve) => {
      let settled = false;
      const done = () => {
        if (settled) {
          return;
        }
        settled = true;
        this.finishWaitResolver = null;
        resolve();
      };
      this.finishWaitResolver = done;
      setTimeout(() => {
        done();
      }, timeoutMs);
    });
  }

  private resolvePendingFinish(): void {
    if (this.finishWaitResolver !== null) {
      const fn = this.finishWaitResolver;
      this.finishWaitResolver = null;
      fn();
    }
  }

  private async stopAudioCapturerOnly(): Promise<void> {
    const cap = this.audioCapturer;
    this.audioCapturer = null;
    if (!cap) {
      return;
    }
    try {
      await cap.stop();
    } catch (_) {
      // 忽略未启动或已停止错误
    }
    try {
      await cap.release();
    } catch (_) {
      // 忽略
    }
  }
}
