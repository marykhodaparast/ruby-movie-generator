
require "digest"
require "fileutils"
require "json"
require "open3"
require "tempfile"

class TrailerGenerator
  class GenerationError < StandardError; end

  def initialize(seed:, index:, title:)
    @seed = seed.to_s
    @index = Integer(index)
    @title = title.to_s

    @source_dir = Rails.root.join("public/trailer_sources")
    @output_dir = Rails.root.join("public/generated_trailers")
    @font_path = Rails.root.join("public/fonts/DejaVuSans-Bold.ttf")
  end

  def call
    validate!

    FileUtils.mkdir_p(@output_dir)

    output_path = @output_dir.join("#{trailer_key}.mp4")

    return output_path.to_s if valid_trailer?(output_path)

    source = select_source
    duration = 5 + deterministic_number("duration") % 4

    generate_video(source, duration, output_path)

    output_path.to_s
  end

  private

  def validate!
    raise ArgumentError, "Seed cannot be empty" if @seed.empty?
    raise ArgumentError, "Index must be positive" unless @index.positive?
    raise ArgumentError, "Title cannot be empty" if @title.empty?

    raise GenerationError, "Font file not found" unless File.file?(@font_path)

    unless Dir.exist?(@source_dir) &&
           Dir.glob(@source_dir.join("*.mp4")).any?
      raise GenerationError, "No source videos found"
    end
  end


  def valid_trailer?(path)
    return false unless File.file?(path)
    return false unless File.size(path).positive?

    command = [
      "ffprobe",
      "-v", "error",
      "-show_entries", "stream=codec_type:format=duration",
      "-of", "json",
      path.to_s
    ]

    stdout, _stderr, status = Open3.capture3(*command)

    return false unless status.success?

    metadata = JSON.parse(stdout)
    streams = metadata.fetch("streams", [])
    duration = metadata.dig("format", "duration").to_f

    streams.any? { |stream| stream["codec_type"] == "video" } &&
      duration.positive?
  rescue JSON::ParserError, KeyError, TypeError, SystemCallError
    false
  end


  def sources
    Dir.glob(@source_dir.join("*.mp4")).sort
  end

  def select_source
    sources.fetch(deterministic_number("source") % sources.length)
  end

  def deterministic_number(purpose)
    Digest::SHA256.hexdigest(
      "#{@seed}:#{@index}:#{purpose}"
    )[0, 16].to_i(16)
  end

  def trailer_key
    Digest::SHA256.hexdigest(
      "#{@seed}:#{@index}:#{@title}"
    )
  end

  def generate_video(source, duration, output_path)
    Tempfile.create([ "trailer-title", ".txt" ]) do |text_file|
      text_file.write(@title)
      text_file.flush

      filter = [
        "scale=1280:720:force_original_aspect_ratio=decrease",
        "pad=1280:720:(ow-iw)/2:(oh-ih)/2",
        "drawtext=fontfile=#{escape_filter_path(@font_path)}:" \
        "textfile=#{escape_filter_path(text_file.path)}:" \
        "fontcolor=white:fontsize=48:" \
        "x=(w-text_w)/2:y=h-text_h-60:" \
        "box=1:boxcolor=black@0.55:boxborderw=18"
      ].join(",")

      command = [
        "ffmpeg",
        "-y",
        "-i", source,
        "-t", duration.to_s,
        "-vf", filter,
        "-an",
        "-c:v", "libx264",
        "-pix_fmt", "yuv420p",
        "-movflags", "+faststart",
        output_path.to_s
      ]

      success = false

      begin
        _stdout, stderr, status = Open3.capture3(*command)

        unless status.success?
          raise GenerationError, "FFmpeg failed: #{stderr}"
        end

        unless valid_trailer?(output_path)
        raise GenerationError, "FFmpeg produced an invalid video file"
        end

      success = true
      rescue GenerationError
        raise
      rescue StandardError => e
        raise GenerationError, "Video generation failed: #{e.message}"
      ensure
        FileUtils.rm_f(output_path) unless success
      end
    end
  end


  def escape_filter_path(path)
    path.to_s.gsub(/([\\:'\[\],;= ])/) { |char| "\\#{char}" }
  end
end
