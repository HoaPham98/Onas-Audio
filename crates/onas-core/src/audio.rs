use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use cpal::{SampleFormat, Stream, StreamConfig};
use ringbuf::traits::{Consumer, Observer, Producer, Split};
use ringbuf::{HeapCons, HeapProd, HeapRb};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::Arc;

pub struct AudioOutputInfo {
    pub sample_rate: u32,
    pub channels: u16,
    pub device_name: String,
}

struct SharedState {
    stopped: AtomicBool,
    active_stream: AtomicBool,
    has_audio: AtomicBool,
    underruns: AtomicU64,
}

#[derive(Clone)]
pub struct StopHandle {
    shared: Arc<SharedState>,
}

impl StopHandle {
    pub fn trigger(&self) {
        self.shared.stopped.store(true, Ordering::Release);
        self.shared.active_stream.store(false, Ordering::Release);
        self.shared.has_audio.store(false, Ordering::Release);
    }
}

pub struct AudioPlayer {
    _stream: Stream,
    producer: HeapProd<f32>,
    shared: Arc<SharedState>,
    dst_sample_rate: u32,
    dst_channels: u16,
    device_name: String,
}

// AudioPlayer owns a cpal::Stream which on Windows WASAPI may not be Send by marker,
// but we keep AudioPlayer strictly on the dedicated TTS worker thread.
impl AudioPlayer {
    pub fn open_default() -> Result<Self, String> {
        let host = cpal::default_host();
        let device = host
            .default_output_device()
            .ok_or_else(|| "No default audio output device found".to_string())?;
        let device_name = device.name().unwrap_or_else(|_| "Default Output".to_string());

        let (config, sample_format) = select_output_config(&device)?;
        let dst_sample_rate = config.sample_rate.0;
        let dst_channels = config.channels;

        // Buffer up to 30 seconds of stereo audio at the negotiated device rate.
        let capacity = (dst_sample_rate as usize)
            .saturating_mul(dst_channels as usize)
            .saturating_mul(30);
        let rb = HeapRb::<f32>::new(capacity);
        let (producer, mut consumer) = rb.split();

        let shared = Arc::new(SharedState {
            stopped: AtomicBool::new(false),
            active_stream: AtomicBool::new(false),
            has_audio: AtomicBool::new(false),
            underruns: AtomicU64::new(0),
        });
        let shared_cb = Arc::clone(&shared);

        let err_fn = |err| {
            eprintln!("[cpal] audio output stream error: {err}");
        };

        let stream = match sample_format {
            SampleFormat::F32 => device.build_output_stream(
                &config,
                move |data: &mut [f32], _| {
                    drain_to_f32(&mut consumer, &shared_cb, data);
                },
                err_fn,
                None,
            ),
            SampleFormat::I16 => device.build_output_stream(
                &config,
                move |data: &mut [i16], _| {
                    drain_to_i16(&mut consumer, &shared_cb, data);
                },
                err_fn,
                None,
            ),
            other => {
                return Err(format!("Unsupported cpal sample format: {other:?}"));
            }
        }
        .map_err(|e| format!("Failed to build audio output stream: {e}"))?;

        stream
            .play()
            .map_err(|e| format!("Failed to start audio output stream: {e}"))?;

        Ok(Self {
            _stream: stream,
            producer,
            shared,
            dst_sample_rate,
            dst_channels,
            device_name,
        })
    }

    pub fn stop_handle(&self) -> StopHandle {
        StopHandle {
            shared: Arc::clone(&self.shared),
        }
    }

    pub fn info(&self) -> AudioOutputInfo {
        AudioOutputInfo {
            sample_rate: self.dst_sample_rate,
            channels: self.dst_channels,
            device_name: self.device_name.clone(),
        }
    }

    pub fn begin_utterance(&mut self) {
        self.flush_producer_drain();
        self.shared.stopped.store(false, Ordering::Release);
        self.shared.has_audio.store(false, Ordering::Release);
        self.shared.underruns.store(0, Ordering::Release);
        self.shared.active_stream.store(true, Ordering::Release);
    }

    pub fn end_generation(&self) {
        self.shared.active_stream.store(false, Ordering::Release);
    }

    pub fn is_stopped(&self) -> bool {
        self.shared.stopped.load(Ordering::Acquire)
    }

    pub fn underrun_count(&self) -> u64 {
        self.shared.underruns.load(Ordering::Acquire)
    }

    pub fn push_interleaved(&mut self, samples: &[f32], src_rate: u32, src_channels: u16) {
        if samples.is_empty() || self.is_stopped() {
            return;
        }
        let adapted = adapt_pcm_interleaved(
            samples,
            src_rate,
            src_channels,
            self.dst_sample_rate,
            self.dst_channels,
        );
        self.shared.has_audio.store(true, Ordering::Release);
        let _ = self.producer.push_slice(&adapted);
    }

    fn flush_producer_drain(&self) {
        self.shared.stopped.store(true, Ordering::Release);
        // Give the audio callback a brief moment if needed; setting stopped=true causes
        // the next callback tick to skip all occupied samples.
    }
}

fn select_output_config(device: &cpal::Device) -> Result<(StreamConfig, SampleFormat), String> {
    if let Ok(configs) = device.supported_output_configs() {
        for range in configs {
            if range.channels() == 2
                && range.sample_format() == SampleFormat::F32
                && range.min_sample_rate().0 <= 48_000
                && range.max_sample_rate().0 >= 48_000
            {
                return Ok((
                    range.with_sample_rate(cpal::SampleRate(48_000)).into(),
                    SampleFormat::F32,
                ));
            }
        }
    }
    let default_cfg = device
        .default_output_config()
        .map_err(|e| format!("Failed to query default output config: {e}"))?;
    let format = default_cfg.sample_format();
    Ok((default_cfg.into(), format))
}

fn drain_to_f32(consumer: &mut HeapCons<f32>, shared: &SharedState, out: &mut [f32]) {
    if shared.stopped.load(Ordering::Acquire) {
        let len = consumer.occupied_len();
        if len > 0 {
            consumer.skip(len);
        }
        out.fill(0.0);
        return;
    }

    let read = consumer.pop_slice(out);
    if read < out.len() {
        out[read..].fill(0.0);
        if shared.active_stream.load(Ordering::Acquire) && shared.has_audio.load(Ordering::Acquire) {
            shared.underruns.fetch_add(1, Ordering::Relaxed);
        }
    }
}

fn drain_to_i16(consumer: &mut HeapCons<f32>, shared: &SharedState, out: &mut [i16]) {
    if shared.stopped.load(Ordering::Acquire) {
        let len = consumer.occupied_len();
        if len > 0 {
            consumer.skip(len);
        }
        out.fill(0);
        return;
    }

    let mut tmp = vec![0.0_f32; out.len()];
    let read = consumer.pop_slice(&mut tmp);
    for (dst, &src) in out.iter_mut().zip(tmp.iter()) {
        let clamped = src.clamp(-1.0, 1.0);
        *dst = (clamped * i16::MAX as f32) as i16;
    }
    if read < out.len() && shared.active_stream.load(Ordering::Acquire) && shared.has_audio.load(Ordering::Acquire) {
        shared.underruns.fetch_add(1, Ordering::Relaxed);
    }
}

/// Adapts interleaved f32 PCM from `(src_rate, src_channels)` to `(dst_rate, dst_channels)`
/// using channel mapping and linear resampling when rates differ.
pub fn adapt_pcm_interleaved(
    samples: &[f32],
    src_rate: u32,
    src_channels: u16,
    dst_rate: u32,
    dst_channels: u16,
) -> Vec<f32> {
    let src_ch = src_channels.max(1) as usize;
    let dst_ch = dst_channels.max(1) as usize;
    if src_rate == dst_rate && src_ch == dst_ch {
        return samples.to_vec();
    }

    let src_frames = samples.len() / src_ch;
    if src_frames == 0 {
        return Vec::new();
    }

    let dst_frames = if src_rate == dst_rate {
        src_frames
    } else {
        ((src_frames as u64 * dst_rate as u64) / src_rate as u64).max(1) as usize
    };

    let mut out = Vec::with_capacity(dst_frames * dst_ch);
    let ratio = src_rate as f64 / dst_rate as f64;

    for dst_i in 0..dst_frames {
        let src_pos = if src_rate == dst_rate {
            dst_i as f64
        } else {
            (dst_i as f64) * ratio
        };
        let idx0 = (src_pos.floor() as usize).min(src_frames - 1);
        let idx1 = (idx0 + 1).min(src_frames - 1);
        let frac = (src_pos - idx0 as f64) as f32;

        for ch in 0..dst_ch {
            let sample = if dst_ch == 1 && src_ch > 1 {
                let mut sum0 = 0.0_f32;
                let mut sum1 = 0.0_f32;
                for s_ch in 0..src_ch {
                    sum0 += samples[idx0 * src_ch + s_ch];
                    sum1 += samples[idx1 * src_ch + s_ch];
                }
                let s0 = sum0 / src_ch as f32;
                let s1 = sum1 / src_ch as f32;
                s0 + (s1 - s0) * frac
            } else {
                let s_ch = ch % src_ch;
                let s0 = samples[idx0 * src_ch + s_ch];
                let s1 = samples[idx1 * src_ch + s_ch];
                s0 + (s1 - s0) * frac
            };
            out.push(sample);
        }
    }

    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ringbuf_push_drain_and_stop_flush() {
        let rb = HeapRb::<f32>::new(64);
        let (mut prod, mut cons) = rb.split();
        let shared = SharedState {
            stopped: AtomicBool::new(false),
            active_stream: AtomicBool::new(true),
            has_audio: AtomicBool::new(true),
            underruns: AtomicU64::new(0),
        };

        prod.push_slice(&[0.25, -0.25, 0.5, -0.5]);
        let mut out = [0.0_f32; 4];
        drain_to_f32(&mut cons, &shared, &mut out);
        assert_eq!(out, [0.25, -0.25, 0.5, -0.5]);
        assert_eq!(shared.underruns.load(Ordering::Relaxed), 0);

        // Next drain with empty ringbuf while active_stream & has_audio increments underrun.
        drain_to_f32(&mut cons, &shared, &mut out);
        assert_eq!(out, [0.0; 4]);
        assert_eq!(shared.underruns.load(Ordering::Relaxed), 1);

        // Stop flushes remaining samples and outputs silence without incrementing underrun.
        prod.push_slice(&[1.0, 1.0, 1.0, 1.0]);
        shared.stopped.store(true, Ordering::Release);
        drain_to_f32(&mut cons, &shared, &mut out);
        assert_eq!(out, [0.0; 4]);
        assert_eq!(cons.occupied_len(), 0);
        assert_eq!(shared.underruns.load(Ordering::Relaxed), 1);
    }

    #[test]
    fn adapt_pcm_passthrough_and_resample() {
        let input = vec![0.1, 0.2, 0.3, 0.4];
        let same = adapt_pcm_interleaved(&input, 48_000, 2, 48_000, 2);
        assert_eq!(same, input);

        // 48k stereo -> 44.1k stereo preserves approximate duration.
        let one_sec_48k = vec![0.5_f32; 48_000 * 2];
        let resampled = adapt_pcm_interleaved(&one_sec_48k, 48_000, 2, 44_100, 2);
        assert_eq!(resampled.len(), 44_100 * 2);
        assert!((resampled[0] - 0.5).abs() < 1e-5);

        // Stereo -> mono averages channels.
        let stereo = vec![0.2, 0.6, -0.4, 0.4];
        let mono = adapt_pcm_interleaved(&stereo, 48_000, 2, 48_000, 1);
        assert_eq!(mono.len(), 2);
        assert!((mono[0] - 0.4).abs() < 1e-5);
        assert!((mono[1] - 0.0).abs() < 1e-5);
    }
}
