import { execFile } from 'node:child_process';
import { link, mkdir, mkdtemp, readdir, realpath, rm, stat, statfs } from 'node:fs/promises';
import { basename, dirname, extname, join, resolve } from 'node:path';
import { promisify } from 'node:util';

const execute = promisify(execFile);
const scale = 4;
const maxSeconds = 15;
const maxFrames = 450;
const maxOutputPixels = 3840 * 2160;
const maxOutputPixelFrames = 1_500_000_000;
const inputFormats = 'mov,matroska,webm,avi';
const ffmpegTimeoutMs = 300_000;
const cancellation = new AbortController();

async function run(executable, args, label, timeout = ffmpegTimeoutMs) {
  try {
    return (await execute(executable, args, {
      windowsHide: true,
      maxBuffer: 4 * 1024 * 1024,
      timeout,
      signal: cancellation.signal,
    })).stdout;
  } catch (error) {
    cancellation.signal.throwIfAborted();
    const details = typeof error.stderr === 'string' ? error.stderr.trim().split(/\r?\n/).slice(-3).join('\n') : '';
    throw new Error(label + ' failed' + (details ? ':\n' + details : ': ' + (error.code || error.message)), { cause: error });
  }
}

async function probe(args, input) {
  const stdout = await run('ffprobe', ['-v', 'error', ...args, '-of', 'json', input], 'FFprobe');
  return JSON.parse(stdout);
}

async function inspectInput(input) {
  const metadata = await probe([
    '-protocol_whitelist', 'file', '-format_whitelist', inputFormats,
    '-select_streams', 'V:0',
    '-show_entries', 'format=start_time,duration:stream=width,height,avg_frame_rate,sample_aspect_ratio,color_transfer:stream_side_data=rotation',
  ], input);
  const video = metadata.streams?.[0];
  const duration = Number(metadata.format?.duration);
  const rateString = video?.avg_frame_rate || '';
  const [numerator, denominator] = rateString.split('/').map(Number);
  const rate = numerator / denominator;
  if (!Number.isFinite(duration) || duration <= 0 || duration > maxSeconds || !/^\d+\/\d+$/.test(rateString)
      || !Number.isFinite(rate) || rate < 1 || rate > 60) {
    throw new Error('Use a clip up to 15 seconds at a constant frame rate between 1 and 60 fps.');
  }
  const { width, height, sample_aspect_ratio: aspect, color_transfer: transfer, side_data_list: sideData } = video;
  const outputWidth = width * scale;
  const outputHeight = height * scale;
  if (outputWidth > 3840 || outputHeight > 2160 || outputWidth * outputHeight > maxOutputPixels
      || !Number.isInteger(width) || !Number.isInteger(height) || width < 16 || height < 16) {
    throw new Error('Use a clip between 16×16 and 960×540 pixels for 4× enhancement.');
  }
  if ((aspect && !['0:1', '1:1', 'N/A'].includes(aspect))
      || sideData?.some(item => item.rotation)
      || ['smpte2084', 'arib-std-b67'].includes(transfer)) {
    throw new Error('Use an SDR clip with square pixels and its rotation already applied.');
  }

  const timings = await probe([
    '-protocol_whitelist', 'file', '-format_whitelist', inputFormats,
    '-select_streams', 'V:0', '-read_intervals', '%+16',
    '-show_frames', '-show_entries', 'frame=best_effort_timestamp_time',
  ], input);
  const timestamps = timings.frames?.map(frame => Number(frame.best_effort_timestamp_time)) || [];
  const beginning = timestamps[0];
  const frameCount = timestamps.length;
  const frameDuration = frameCount / rate;
  const formatStart = Number(metadata.format?.start_time || 0);
  if (!frameCount || frameCount > maxFrames || frameDuration > maxSeconds + 0.001
      || !Number.isFinite(formatStart) || timestamps.some((time, index) => !Number.isFinite(time)
        || Math.abs(time - beginning - index / rate) > 0.002)) {
    throw new Error('Use a constant-frame-rate clip with valid timestamps and at most 450 frames.');
  }
  const outputPixelFrames = outputWidth * outputHeight * frameCount;
  if (outputPixelFrames > maxOutputPixelFrames) {
    throw new Error('Clip exceeds the temporary-storage budget. Shorten it or reduce its resolution.');
  }
  return { rateString, frameCount, frameDuration, audioOffset: formatStart - beginning,
    outputWidth, outputHeight, estimatedBytes: 5 * outputPixelFrames + 256 * 1024 * 1024 };
}

async function validateFrames(directory, count) {
  const names = (await readdir(directory)).filter(name => name.endsWith('.png')).sort();
  if (names.length !== count || names.some((name, index) => name !== String(index + 1).padStart(6, '0') + '.png')) {
    throw new Error('The frame sequence is incomplete.');
  }
}

async function enhance(input, output, executable, reduceNoise) {
  if (extname(output).toLowerCase() !== '.mp4') {
    throw new Error('Choose a new output filename with an .mp4 extension.');
  }
  if (!(await stat(input)).isFile() || !(await stat(executable)).isFile()) {
    throw new Error('Choose a local video file and the Real-ESRGAN executable.');
  }
  const esrgan = await realpath(executable);
  const models = join(dirname(esrgan), 'models');
  try {
    await Promise.all(['realesrgan-x4plus.param', 'realesrgan-x4plus.bin'].map(file => stat(join(models, file))));
  } catch {
    throw new Error('Keep the Real-ESRGAN release models folder beside the executable.');
  }

  const outputDirectory = await realpath(dirname(output));
  const destination = join(outputDirectory, basename(output));
  try {
    await stat(destination);
    throw new Error('Output already exists. Choose a new filename.');
  } catch (error) {
    if (error.code !== 'ENOENT') throw error;
  }

  const video = await inspectInput(input);
  const { bavail, bsize } = await statfs(outputDirectory);
  if (bavail * bsize < video.estimatedBytes) {
    throw new Error('Free more space in the output folder before enhancing this clip.');
  }
  const work = await mkdtemp(join(outputDirectory, '.vidlooma-ai-'));
  try {
    const frames = join(work, 'frames');
    const enhanced = join(work, 'enhanced');
    await Promise.all([mkdir(frames), mkdir(enhanced)]);
    const framePattern = directory => join(directory.replaceAll('%', '%%'), '%06d.png');
    console.error(reduceNoise ? 'Extracting frames and reducing noise…' : 'Extracting video frames…');
    const frameFilters = reduceNoise ? ['-vf', 'hqdn3d=2:1.5:3:2.25'] : [];
    await run('ffmpeg', [
      '-hide_banner', '-loglevel', 'error', '-nostdin', '-xerror', '-protocol_whitelist', 'file',
      '-format_whitelist', inputFormats, '-i', input, '-map', '0:V:0',
      ...frameFilters, '-frames:v', String(video.frameCount + 1), '-fps_mode', 'passthrough', framePattern(frames),
    ], 'Frame extraction');
    await validateFrames(frames, video.frameCount);

    console.error('Enhancing frames with Real-ESRGAN…');
    await run(esrgan, [
      '-i', frames, '-o', enhanced, '-m', models, '-n', 'realesrgan-x4plus', '-s', String(scale), '-f', 'png',
    ], 'Real-ESRGAN', 30 * 60 * 1000);
    await validateFrames(enhanced, video.frameCount);
    const enhancedFrame = await probe([
      '-select_streams', 'v:0', '-show_entries', 'stream=width,height',
    ], join(enhanced, '000001.png'));
    const { width, height } = enhancedFrame.streams?.[0] || {};
    if (width !== video.outputWidth || height !== video.outputHeight) {
      throw new Error('The enhancer returned an unexpected output resolution.');
    }

    console.error('Encoding MP4…');
    const staged = join(work, 'result.mp4');
    await run('ffmpeg', [
      '-hide_banner', '-loglevel', 'error', '-nostdin', '-xerror',
      '-framerate', video.rateString, '-i', framePattern(enhanced),
      '-itsoffset', String(video.audioOffset), '-protocol_whitelist', 'file', '-format_whitelist', inputFormats,
      '-i', input, '-map', '0:v:0', '-map', '1:a:0?', '-map_metadata', '-1', '-map_chapters', '-1',
      '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-preset', 'veryfast', '-crf', '18', '-c:a', 'aac',
      '-t', video.frameDuration.toFixed(6), '-movflags', '+faststart', staged,
    ], 'MP4 encoding');
    cancellation.signal.throwIfAborted();
    await link(staged, destination);
    console.log(destination);
  } finally {
    if (dirname(work) === outputDirectory && basename(work).startsWith('.vidlooma-ai-')) {
      await rm(work, { recursive: true, force: true, maxRetries: 3 });
    }
  }
}

const args = process.argv.slice(2);
const reduceNoise = args.length === 4 && args[3] === '--reduce-noise';
const usage = 'Usage: node enhance-video.mjs INPUT OUTPUT.mp4 PATH_TO_REALESRGAN_EXE [--reduce-noise]';
if (args.length !== 3 && !reduceNoise) {
  console.error(usage);
  process.exitCode = 1;
} else {
  try {
    process.once('SIGINT', () => cancellation.abort(new Error('Enhancement canceled.')));
    if (process.env.VIDLOOMA_ENHANCE_CANCEL === 'stdin') {
      process.stdin.once('data', () => cancellation.abort(new Error('Enhancement canceled.')));
    }
    const [input, output, executable] = args.slice(0, 3).map(path => resolve(path));
    await enhance(input, output, executable, reduceNoise);
  } catch (error) {
    console.error(error.message);
    process.exitCode = 1;
  } finally {
    if (process.env.VIDLOOMA_ENHANCE_CANCEL === 'stdin') process.stdin.pause();
  }
}
