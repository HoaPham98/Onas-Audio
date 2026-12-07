use std::fs::{self, File};
use std::io::{BufReader, BufWriter, Read, Seek, SeekFrom, Write};
use std::path::{Path, PathBuf};

/// Converts interleaved multi-channel PCM into mono `f32`.
pub fn to_mono(samples: &[f32], channels: u16) -> Vec<f32> {
    let ch = channels.max(1) as usize;
    if ch == 1 {
        return samples.to_vec();
    }
    let frames = samples.len() / ch;
    let mut mono = Vec::with_capacity(frames);
    for f in 0..frames {
        let mut sum = 0.0_f32;
        for c in 0..ch {
            sum += samples[f * ch + c];
        }
        mono.push(sum / ch as f32);
    }
    mono
}

/// Linearly resamples mono `f32` PCM from `src_rate` to `dst_rate`.
pub fn resample_mono_f32(samples: &[f32], src_rate: u32, dst_rate: u32) -> Vec<f32> {
    if samples.is_empty() || src_rate == dst_rate {
        return samples.to_vec();
    }
    let src_frames = samples.len();
    let dst_frames = ((src_frames as u64 * dst_rate as u64) / src_rate.max(1) as u64).max(1) as usize;
    let ratio = src_rate as f64 / dst_rate as f64;
    let mut out = Vec::with_capacity(dst_frames);
    for dst_i in 0..dst_frames {
        let src_pos = (dst_i as f64) * ratio;
        let idx0 = (src_pos.floor() as usize).min(src_frames - 1);
        let idx1 = (idx0 + 1).min(src_frames - 1);
        let frac = (src_pos - idx0 as f64) as f32;
        let s0 = samples[idx0];
        let s1 = samples[idx1];
        out.push(s0 + (s1 - s0) * frac);
    }
    out
}

/// Metadata returned when an atomic WAV cache file is finalized.
#[derive(Debug, Clone)]
pub struct WavWriteResult {
    pub file_path: String,
    pub duration_ms: u64,
    pub size_bytes: u64,
}

/// Input segment when assembling a full-chapter WAV archive.
#[derive(Debug, Clone)]
pub struct MergeSegmentInput {
    pub wav_path: Option<String>,
    pub pause_ms: u32,
}

/// Start/end timestamp (in milliseconds) of a merged segment inside a chapter archive.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SegmentOffsetMs {
    pub start_ms: u64,
    pub end_ms: u64,
}

/// Result of merging all chapter utterances into a single WAV archive.
#[derive(Debug, Clone)]
pub struct MergedChapterWav {
    pub file_path: String,
    pub duration_ms: u64,
    pub size_bytes: u64,
    pub segment_offsets: Vec<SegmentOffsetMs>,
}

/// Writes mono 16-bit PCM WAV via a `.tmp` file and atomically renames on [finalize].
/// If dropped without calling [finalize], the `.tmp` file is removed cleanly.
pub struct AtomicWavWriter {
    tmp_path: PathBuf,
    final_path: PathBuf,
    writer: Option<BufWriter<File>>,
    sample_rate: u32,
    total_frames: u64,
    finalized: bool,
}

impl AtomicWavWriter {
    pub fn create(final_path: &Path, sample_rate: u32) -> Result<Self, String> {
        if let Some(parent) = final_path.parent() {
            fs::create_dir_all(parent)
                .map_err(|e| format!("Failed to create cache dir {}: {e}", parent.display()))?;
        }
        let tmp_path = final_path.with_extension("wav.tmp");
        let file = File::create(&tmp_path)
            .map_err(|e| format!("Failed to create temp WAV {}: {e}", tmp_path.display()))?;
        let mut writer = BufWriter::new(file);
        write_wav_header(&mut writer, sample_rate, 0)?;

        Ok(Self {
            tmp_path,
            final_path: final_path.to_path_buf(),
            writer: Some(writer),
            sample_rate: sample_rate.max(8_000),
            total_frames: 0,
            finalized: false,
        })
    }

    pub fn push_interleaved(&mut self, samples: &[f32], channels: u16) -> Result<(), String> {
        if samples.is_empty() {
            return Ok(());
        }
        let mono = to_mono(samples, channels);
        let writer = self
            .writer
            .as_mut()
            .ok_or_else(|| "WAV writer already closed".to_string())?;
        for sample in &mono {
            let clamped = sample.clamp(-1.0, 1.0);
            let s16 = (clamped * i16::MAX as f32) as i16;
            writer
                .write_all(&s16.to_le_bytes())
                .map_err(|e| format!("WAV write failed: {e}"))?;
        }
        self.total_frames += mono.len() as u64;
        Ok(())
    }

    pub fn push_silence_ms(&mut self, duration_ms: u32) -> Result<(), String> {
        if duration_ms == 0 {
            return Ok(());
        }
        let frames = ((self.sample_rate as u64) * (duration_ms as u64)) / 1000;
        let writer = self
            .writer
            .as_mut()
            .ok_or_else(|| "WAV writer already closed".to_string())?;
        let zero_chunk = [0_u8; 4096];
        let mut remaining_bytes = frames * 2;
        while remaining_bytes > 0 {
            let n = (remaining_bytes as usize).min(zero_chunk.len());
            writer
                .write_all(&zero_chunk[..n])
                .map_err(|e| format!("WAV silence write failed: {e}"))?;
            remaining_bytes -= n as u64;
        }
        self.total_frames += frames;
        Ok(())
    }

    pub fn total_frames(&self) -> u64 {
        self.total_frames
    }

    pub fn finalize(mut self) -> Result<WavWriteResult, String> {
        let mut writer = self
            .writer
            .take()
            .ok_or_else(|| "WAV writer missing".to_string())?;
        let data_bytes = self.total_frames * 2;
        writer
            .flush()
            .map_err(|e| format!("WAV flush failed: {e}"))?;
        let mut file = writer
            .into_inner()
            .map_err(|e| format!("WAV inner unwrap failed: {e}"))?;
        file.seek(SeekFrom::Start(0))
            .map_err(|e| format!("WAV seek failed: {e}"))?;
        write_wav_header(&mut file, self.sample_rate, data_bytes)?;
        file.sync_all()
            .map_err(|e| format!("WAV sync failed: {e}"))?;
        drop(file);

        rename_with_retry(&self.tmp_path, &self.final_path)?;
        self.finalized = true;

        let duration_ms = (self.total_frames * 1000) / (self.sample_rate as u64);
        let size_bytes = 44 + data_bytes;
        Ok(WavWriteResult {
            file_path: self.final_path.display().to_string(),
            duration_ms,
            size_bytes,
        })
    }
}

/// Renames `src` to `dst`, retrying briefly when Windows AV/Defender or an
/// audio reader holds a transient sharing/access lock on `dst`.
fn rename_with_retry(src: &Path, dst: &Path) -> Result<(), String> {
    const BACKOFF_MS: [u64; 4] = [15, 30, 60, 120];

    for attempt in 0..=BACKOFF_MS.len() {
        if dst.exists() {
            let _ = fs::remove_file(dst);
        }
        match fs::rename(src, dst) {
            Ok(()) => return Ok(()),
            Err(err) => {
                let is_retryable = err.kind() == std::io::ErrorKind::PermissionDenied
                    || matches!(err.raw_os_error(), Some(5) | Some(32));
                if is_retryable && attempt < BACKOFF_MS.len() {
                    std::thread::sleep(std::time::Duration::from_millis(BACKOFF_MS[attempt]));
                    continue;
                }
                return Err(format!("Atomic WAV rename failed: {err}"));
            }
        }
    }
    unreachable!()
}

impl Drop for AtomicWavWriter {
    fn drop(&mut self) {
        if !self.finalized {
            self.writer.take();
            let _ = fs::remove_file(&self.tmp_path);
        }
    }
}

fn write_wav_header<W: Write>(w: &mut W, sample_rate: u32, data_bytes: u64) -> Result<(), String> {
    let data_u32 = data_bytes.min(u32::MAX as u64 - 36) as u32;
    let riff_size = 36 + data_u32;
    let byte_rate = sample_rate * 2;
    let mut header = [0_u8; 44];
    header[0..4].copy_from_slice(b"RIFF");
    header[4..8].copy_from_slice(&riff_size.to_le_bytes());
    header[8..12].copy_from_slice(b"WAVE");
    header[12..16].copy_from_slice(b"fmt ");
    header[16..20].copy_from_slice(&16_u32.to_le_bytes());
    header[20..22].copy_from_slice(&1_u16.to_le_bytes()); // PCM
    header[22..24].copy_from_slice(&1_u16.to_le_bytes()); // Mono
    header[24..28].copy_from_slice(&sample_rate.to_le_bytes());
    header[28..32].copy_from_slice(&byte_rate.to_le_bytes());
    header[32..34].copy_from_slice(&2_u16.to_le_bytes()); // block align
    header[34..36].copy_from_slice(&16_u16.to_le_bytes()); // bits per sample
    header[36..40].copy_from_slice(b"data");
    header[40..44].copy_from_slice(&data_u32.to_le_bytes());
    w.write_all(&header)
        .map_err(|e| format!("Failed to write WAV header: {e}"))
}

/// Reads mono `f32` PCM samples from a cached WAV file starting at [start_ms].
pub fn read_wav_mono_f32(path: &Path, start_ms: u64) -> Result<(u32, Vec<f32>), String> {
    let file = File::open(path)
        .map_err(|e| format!("Failed to open WAV {}: {e}", path.display()))?;
    let mut reader = BufReader::new(file);
    let mut header = [0_u8; 44];
    reader
        .read_exact(&mut header)
        .map_err(|e| format!("Invalid WAV header in {}: {e}", path.display()))?;

    if &header[0..4] != b"RIFF" || &header[8..12] != b"WAVE" {
        return Err(format!("Not a RIFF/WAVE file: {}", path.display()));
    }
    let channels = u16::from_le_bytes([header[22], header[23]]).max(1);
    let sample_rate = u32::from_le_bytes([header[24], header[25], header[26], header[27]]).max(8_000);
    let start_frame = ((sample_rate as u64) * start_ms) / 1000;
    let skip_bytes = start_frame * (channels as u64) * 2;
    let _ = reader.seek(SeekFrom::Current(skip_bytes as i64));

    let mut raw = Vec::new();
    reader
        .read_to_end(&mut raw)
        .map_err(|e| format!("Failed to read WAV PCM: {e}"))?;

    let frame_bytes = (channels as usize) * 2;
    let frame_count = raw.len() / frame_bytes;
    let mut mono = Vec::with_capacity(frame_count);

    for f in 0..frame_count {
        let mut sum = 0.0_f32;
        for c in 0..(channels as usize) {
            let idx = (f * (channels as usize) + c) * 2;
            let sample_i16 = i16::from_le_bytes([raw[idx], raw[idx + 1]]);
            sum += sample_i16 as f32 / i16::MAX as f32;
        }
        mono.push(sum / channels as f32);
    }

    Ok((sample_rate, mono))
}

/// Merges a sequence of utterance WAV files and silence pauses into one chapter WAV.
pub fn merge_chapter_wav(
    segments: &[MergeSegmentInput],
    output_path: &Path,
    default_sample_rate: u32,
) -> Result<MergedChapterWav, String> {
    let mut sample_rate = default_sample_rate.max(8_000);
    // Detect sample rate from first available WAV segment if any.
    for seg in segments {
        if let Some(ref p_str) = seg.wav_path {
            if let Ok((sr, _)) = read_wav_mono_f32(Path::new(p_str), 0) {
                sample_rate = sr;
                break;
            }
        }
    }

    let mut writer = AtomicWavWriter::create(output_path, sample_rate)?;
    let mut offsets = Vec::with_capacity(segments.len());

    for seg in segments {
        let start_ms = (writer.total_frames() * 1000) / (sample_rate as u64);
        if let Some(ref wav_path) = seg.wav_path {
            let (sr, mono) = read_wav_mono_f32(Path::new(wav_path), 0)?;
            if sr != sample_rate {
                let adapted = resample_mono_f32(&mono, sr, sample_rate);
                writer.push_interleaved(&adapted, 1)?;
            } else {
                writer.push_interleaved(&mono, 1)?;
            }
        }
        if seg.pause_ms > 0 {
            writer.push_silence_ms(seg.pause_ms)?;
        }
        let end_ms = (writer.total_frames() * 1000) / (sample_rate as u64);
        offsets.push(SegmentOffsetMs { start_ms, end_ms });
    }

    let res = writer.finalize()?;
    Ok(MergedChapterWav {
        file_path: res.file_path,
        duration_ms: res.duration_ms,
        size_bytes: res.size_bytes,
        segment_offsets: offsets,
    })
}

/// Writes an atomic mono 16-bit PCM WAV file containing `duration_ms` of silence.
pub fn write_silence_wav(
    output_path: &Path,
    duration_ms: u32,
    sample_rate: u32,
) -> Result<WavWriteResult, String> {
    let mut writer = AtomicWavWriter::create(output_path, sample_rate)?;
    writer.push_silence_ms(duration_ms)?;
    writer.finalize()
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn temp_dir(name: &str) -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        std::env::temp_dir().join(format!("onas_wav_test_{name}_{nanos}"))
    }

    #[test]
    fn atomic_writer_finalizes_and_cleans_unfinalized_tmp() {
        let dir = temp_dir("atomic");
        let final_path = dir.join("utt_0.wav");
        let tmp_path = final_path.with_extension("wav.tmp");

        // Dropped without finalize -> removes .tmp and never creates final_path.
        {
            let mut w = AtomicWavWriter::create(&final_path, 48_000).unwrap();
            w.push_interleaved(&[0.5, 0.5, -0.5, -0.5], 2).unwrap();
            assert!(tmp_path.exists());
        }
        assert!(!tmp_path.exists());
        assert!(!final_path.exists());

        // Finalized -> renames .tmp to .wav cleanly.
        let mut w = AtomicWavWriter::create(&final_path, 48_000).unwrap();
        let samples = vec![0.25_f32; 48_000 * 2]; // 1s stereo -> 1s mono
        w.push_interleaved(&samples, 2).unwrap();
        let res = w.finalize().unwrap();
        assert_eq!(res.duration_ms, 1000);
        assert!(final_path.exists());
        assert!(!tmp_path.exists());

        // Seek halfway (500 ms) reads ~24,000 mono frames.
        let (sr, half) = read_wav_mono_f32(&final_path, 500).unwrap();
        assert_eq!(sr, 48_000);
        assert_eq!(half.len(), 24_000);

        let _ = fs::remove_dir_all(dir);
    }

    #[test]
    fn merge_chapter_wav_combines_clips_and_pauses() {
        let dir = temp_dir("merge");
        let u0 = dir.join("u0.wav");
        let u1 = dir.join("u1.wav");
        let out = dir.join("chapter.wav");

        let mut w0 = AtomicWavWriter::create(&u0, 48_000).unwrap();
        w0.push_interleaved(&vec![0.1_f32; 24_000], 1).unwrap(); // 500 ms
        w0.finalize().unwrap();

        let mut w1 = AtomicWavWriter::create(&u1, 48_000).unwrap();
        w1.push_interleaved(&vec![0.2_f32; 24_000], 1).unwrap(); // 500 ms
        w1.finalize().unwrap();

        let merged = merge_chapter_wav(
            &[
                MergeSegmentInput {
                    wav_path: Some(u0.display().to_string()),
                    pause_ms: 0,
                },
                MergeSegmentInput {
                    wav_path: None,
                    pause_ms: 500,
                },
                MergeSegmentInput {
                    wav_path: Some(u1.display().to_string()),
                    pause_ms: 0,
                },
            ],
            &out,
            48_000,
        )
        .unwrap();

        assert_eq!(merged.duration_ms, 1500);
        assert_eq!(merged.segment_offsets.len(), 3);
        assert_eq!(
            merged.segment_offsets[0],
            SegmentOffsetMs {
                start_ms: 0,
                end_ms: 500
            }
        );
        assert_eq!(
            merged.segment_offsets[1],
            SegmentOffsetMs {
                start_ms: 500,
                end_ms: 1000
            }
        );
        assert_eq!(
            merged.segment_offsets[2],
            SegmentOffsetMs {
                start_ms: 1000,
                end_ms: 1500
            }
        );

        let _ = fs::remove_dir_all(dir);
    }

    #[test]
    fn write_silence_wav_creates_exact_duration_and_merge_avoids_double_silence() {
        let dir = temp_dir("silence");
        let u0_baked = dir.join("u0_baked.wav");
        let silence_path = dir.join("silence_800.wav");
        let chapter_out = dir.join("chapter.wav");

        // Utterance with 500ms speech + 500ms baked trailing silence.
        let mut w0 = AtomicWavWriter::create(&u0_baked, 48_000).unwrap();
        w0.push_interleaved(&vec![0.1_f32; 24_000], 1).unwrap();
        w0.push_silence_ms(500).unwrap();
        let u0_res = w0.finalize().unwrap();
        assert_eq!(u0_res.duration_ms, 1000);

        // Standalone 800ms silence WAV.
        let sil_res = write_silence_wav(&silence_path, 800, 48_000).unwrap();
        assert_eq!(sil_res.duration_ms, 800);
        let (sr, sil_samples) = read_wav_mono_f32(&silence_path, 0).unwrap();
        assert_eq!(sr, 48_000);
        assert_eq!(sil_samples.len(), 38_400);
        assert!(sil_samples.iter().all(|&s| s == 0.0));

        // Merge: speakable utterance passes pause_ms = 0 (already baked); pause segment passes 800.
        let merged = merge_chapter_wav(
            &[
                MergeSegmentInput {
                    wav_path: Some(u0_baked.display().to_string()),
                    pause_ms: 0,
                },
                MergeSegmentInput {
                    wav_path: None,
                    pause_ms: 800,
                },
            ],
            &chapter_out,
            48_000,
        )
        .unwrap();

        assert_eq!(merged.duration_ms, 1800);
        assert_eq!(
            merged.segment_offsets[0],
            SegmentOffsetMs {
                start_ms: 0,
                end_ms: 1000
            }
        );
        assert_eq!(
            merged.segment_offsets[1],
            SegmentOffsetMs {
                start_ms: 1000,
                end_ms: 1800
            }
        );

        let _ = fs::remove_dir_all(dir);
    }
}
