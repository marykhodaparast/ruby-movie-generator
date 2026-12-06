require "digest"
require "fileutils"
require "json"
require "open3"
require "tempfile"

class TrailerGenerator
  class GenerationError < StandardError; end

  CLIP_COUNT = 3
  CLIP_DURATION = 2.5
  OUTPUT_WIDTH = 1280
  OUTPUT_HEIGHT = 720

  def initialize(seed:, index:, title:)
    @seed = seed.to_s
    @index = Integer(index)
    @title = title.to_s

    @source_dir = Rails.root.join("public/trailer_sources")
    @output_dir = Rails.root.join("public/generated_trailers")
    @lock_dir = Rails.root.join("tmp/trailer_locks")
    @font_path = Rails.root.join("public/fonts/DejaVuSans-Bold.ttf")
  end

  def call
    validate!
    FileUtils.mkdir_p(@output_dir)
    FileUtils.mkdir_p(@lock_dir)

    output_path = @output_dir.join("#{trailer_key}.mp4")
    lock_path = @lock_dir.join("#{trailer_key}.lock")

    File.open(lock_path, "w") do |lock|
      lock.flock(File::LOCK_EX)
      return output_path.to_s if valid_trailer?(output_path)

      generate_video(clip_specs, output_path)
    end

    output_path.to_s
  end

  private

  def validate!
    raise ArgumentError, "Seed cannot be empty" if @seed.empty?
    raise ArgumentError, "Index must be positive" unless @index.positive?
    raise ArgumentError, "Title cannot be empty" if @title.empty?
    raise GenerationError, "Font file not found" unless File.file?(@font_path)

    unless Dir.exist?(@source_dir) && sources.any?
      raise GenerationError, "No source videos found"
    end
  end

  def valid_trailer?(path)
    return false unless File.file?(path) && File.size(path).positive?

    command = [
      "ffprobe", "-v", "error",
      "-show_entries", "stream=codec_type:format=duration",
      "-of", "json", path.to_s
    ]
    stdout, _stderr, status = Open3.capture3(*command)
    return false unless status.success?

    metadata = JSON.parse(stdout)
    streams = metadata.fetch("streams", [])
    duration = metadata.dig("format", "duration").to_f

    streams.any? { |stream| stream["codec_type"] == "video" } &&
      duration >= 5.0
  rescue JSON::ParserError, KeyError, TypeError, SystemCallError
    false
  end

  def sources
    Dir.glob(@source_dir.join("*.mp4")).sort
  end

  def clip_specs
    selected_sources = sources.sort_by do |source|
      deterministic_number("source:#{source}")
    end.first(CLIP_COUNT)

    selected_sources = Array.new(CLIP_COUNT) do |position|
      selected_sources[position % selected_sources.length]
    end

    selected_sources.each_with_index.map do |source, position|
      source_duration = probe_duration(source)
      available_start = [source_duration - CLIP_DURATION, 0].max
      start_time = if available_start.positive?
        (random_fraction("start:#{position}") * available_start).round(3)
      else
        0
      end

      {
        source: source,
        start: start_time,
        speed: 0.9 + random_fraction("speed:#{position}") * 0.2,
        contrast: 0.9 + random_fraction("contrast:#{position}") * 0.3,
        saturation: 0.75 + random_fraction("saturation:#{position}") * 0.7,
        brightness: -0.04 + random_fraction("brightness:#{position}") * 0.08,
        hue: -12 + (deterministic_number("hue:#{position}") % 25),
        crop_x: deterministic_number("crop_x:#{position}") % 161,
        crop_y: deterministic_number("crop_y:#{position}") % 91
      }
    end
  end

  def probe_duration(source)
    command = [
      "ffprobe", "-v", "error",
      "-show_entries", "format=duration",
      "-of", "default=noprint_wrappers=1:nokey=1",
      source
    ]
    stdout, stderr, status = Open3.capture3(*command)
    raise GenerationError, "Could not read source video duration: #{stderr}" unless status.success?

    Float(stdout.strip)
  rescue ArgumentError
    raise GenerationError, "Source video has an invalid duration"
  end

  def random_fraction(purpose)
    (deterministic_number(purpose) % 1_000_001) / 1_000_000.0
  end

  def deterministic_number(purpose)
    Digest::SHA256.hexdigest("#{@seed}:#{@index}:#{purpose}")[0, 16].to_i(16)
  end

  def trailer_key
    Digest::SHA256.hexdigest("#{@seed}:#{@index}:#{@title}")
  end

  def generate_video(specs, output_path)
    Tempfile.create(["trailer-title", ".txt"]) do |text_file|
      text_file.write(@title)
      text_file.flush

      Tempfile.create(["generated-trailer", ".mp4"], @output_dir) do |temporary_file|
        temporary_path = temporary_file.path
        temporary_file.close

        begin
          command = ffmpeg_command(specs, text_file.path, temporary_path)
          _stdout, stderr, status = Open3.capture3(*command)

          unless status.success?
            raise GenerationError, "FFmpeg failed: #{stderr}"
          end
          unless valid_trailer?(temporary_path)
            raise GenerationError, "FFmpeg produced an invalid trailer"
          end

          File.rename(temporary_path, output_path)
        rescue GenerationError
          raise
        rescue StandardError => e
          raise GenerationError, "Video generation failed: #{e.message}"
        ensure
          FileUtils.rm_f(temporary_path)
        end
      end
    end
  end

  def ffmpeg_command(specs, title_path, output_path)
    inputs = specs.flat_map { |spec| ["-i", spec[:source]] }
    filters = specs.each_with_index.map do |spec, position|
      clip_duration = CLIP_DURATION / spec[:speed]
      fade_out_start = [clip_duration - 0.2, 0].max

      "[#{position}:v]" \
        "trim=start=#{spec[:start]}:duration=#{CLIP_DURATION}," \
        "setpts=(PTS-STARTPTS)/#{format('%.4f', spec[:speed])}," \
        "scale=1440:810,crop=#{OUTPUT_WIDTH}:#{OUTPUT_HEIGHT}:" \
        "x=#{spec[:crop_x]}:y=#{spec[:crop_y]}," \
        "fps=25,setsar=1," \
        "eq=contrast=#{format('%.3f', spec[:contrast])}:" \
        "saturation=#{format('%.3f', spec[:saturation])}:" \
        "brightness=#{format('%.3f', spec[:brightness])}," \
        "hue=h=#{spec[:hue]}," \
        "fade=t=in:st=0:d=0.2," \
        "fade=t=out:st=#{format('%.3f', fade_out_start)}:d=0.2" \
        "[clip#{position}]"
    end

    concat_inputs = specs.each_index.map { |position| "[clip#{position}]" }.join
    filters << "#{concat_inputs}concat=n=#{CLIP_COUNT}:v=1:a=0[combined]"
    filters << "[combined]drawtext=fontfile=#{escape_filter_path(@font_path)}:" \
      "textfile=#{escape_filter_path(title_path)}:" \
      "fontcolor=white:fontsize=48:" \
      "x=(w-text_w)/2:y=h-text_h-60:" \
      "box=1:boxcolor=black@0.55:boxborderw=18[out]"

    [
      "ffmpeg", "-y", *inputs,
      "-filter_complex", filters.join(";"),
      "-map", "[out]", "-an",
      "-c:v", "libx264", "-preset", "veryfast",
      "-pix_fmt", "yuv420p",
      "-movflags", "+faststart",
      output_path
    ]
  end

  def escape_filter_path(path)
    path.to_s.gsub(/([\\:'\[\],;= ])/){ |char| "\\\\#{char}" }
  end
end
