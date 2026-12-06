require "test_helper"
require "tmpdir"

class TrailerGeneratorTest < ActiveSupport::TestCase
  setup do
    @output_dir = Dir.mktmpdir("trailers")
    @source_dir = File.join(@output_dir, "sources")
    FileUtils.mkdir_p(@source_dir)
    5.times { |index| File.write(File.join(@source_dir, "source-#{index}.mp4"), "source") }
  end

  teardown do
    FileUtils.remove_entry(@output_dir) if @output_dir && Dir.exist?(@output_dir)
  end

  def build_generator(seed: "123456789", index: 1, title: "Midnight Run")
    generator = TrailerGenerator.new(seed: seed, index: index, title: title)
    generator.instance_variable_set(:@output_dir, Pathname.new(@output_dir))
    generator.instance_variable_set(:@source_dir, Pathname.new(@source_dir))
    generator.instance_variable_set(:@lock_dir, Pathname.new(File.join(@output_dir, "locks")))

    generator.define_singleton_method(:probe_duration) { |_source| 8.5 }
    generator.define_singleton_method(:generate_video) do |_specs, output_path|
      File.write(output_path, "fake video")
    end

    generator
  end

  test "same seed, index and title produce the same trailer path" do
    first = build_generator.call
    second = build_generator.call

    assert_equal first, second
    assert File.exist?(first)
  end

  test "different seeds produce different trailer paths" do
    first = build_generator(seed: "123456789").call
    second = build_generator(seed: "987654321").call

    assert_not_equal first, second
  end

  test "different titles produce different trailer paths" do
    first = build_generator(title: "Midnight Run").call
    second = build_generator(title: "Ocean Mystery").call

    assert_not_equal first, second
  end

  test "existing valid trailer is not generated again" do
    generator = build_generator
    generation_count = 0

    generator.define_singleton_method(:generate_video) do |_specs, output_path|
      generation_count += 1
      File.write(output_path, "fake video")
    end
    generator.define_singleton_method(:valid_trailer?) do |path|
      File.file?(path) && File.size(path).positive?
    end

    first = generator.call
    second = generator.call

    assert_equal first, second
    assert_equal 1, generation_count
  end

  test "trailer uses three distinct source clips and deterministic effects" do
    first_generator = build_generator
    second_generator = build_generator

    first_specs = first_generator.send(:clip_specs)
    second_specs = second_generator.send(:clip_specs)

    assert_equal 3, first_specs.length
    assert_equal 3, first_specs.map { |spec| spec[:source] }.uniq.length
    assert_equal first_specs, second_specs
  end

  test "FFmpeg command concatenates three clips and overlays the movie title" do
    generator = build_generator
    specs = generator.send(:clip_specs)

    command = generator.send(
      :ffmpeg_command,
      specs,
      File.join(@output_dir, "title.txt"),
      File.join(@output_dir, "trailer.mp4")
    )

    filter_graph = command[command.index("-filter_complex") + 1]

    assert_equal 3, command.count("-i")
    assert_includes filter_graph, "concat=n=3:v=1:a=0"
    assert_includes filter_graph, "drawtext="
    assert_includes filter_graph, "textfile="
  end

  test "raises error when seed is empty" do
    error = assert_raises(ArgumentError) { build_generator(seed: "").call }
    assert_equal "Seed cannot be empty", error.message
  end

  test "raises error when index is not positive" do
    error = assert_raises(ArgumentError) { build_generator(index: 0).call }
    assert_equal "Index must be positive", error.message
  end

  test "raises error when title is empty" do
    error = assert_raises(ArgumentError) { build_generator(title: "").call }
    assert_equal "Title cannot be empty", error.message
  end

  test "raises error when no source videos are available" do
    generator = build_generator
    generator.instance_variable_set(
      :@source_dir,
      Pathname.new(File.join(@output_dir, "missing_sources"))
    )

    error = assert_raises(TrailerGenerator::GenerationError) { generator.call }
    assert_equal "No source videos found", error.message
  end

  test "raises error when font file is missing" do
    generator = build_generator
    generator.instance_variable_set(
      :@font_path,
      Pathname.new(File.join(@output_dir, "missing-font.ttf"))
    )

    error = assert_raises(TrailerGenerator::GenerationError) { generator.call }
    assert_equal "Font file not found", error.message
  end

  test "removes incomplete output when FFmpeg fails" do
    generator = build_generator
    generator.singleton_class.remove_method(:generate_video)
    original_capture3 = Open3.method(:capture3)

    Open3.define_singleton_method(:capture3) do |*args|
      output_path = args.last
      File.write(output_path, "incomplete video")
      status = Struct.new(:success?).new(false)
      ["", "simulated FFmpeg error", status]
    end

    error = assert_raises(TrailerGenerator::GenerationError) { generator.call }

    assert_includes error.message, "simulated FFmpeg error"
    assert_empty Dir.glob(File.join(@output_dir, "*.mp4"))
  ensure
    Open3.define_singleton_method(:capture3, original_capture3)
  end
end
