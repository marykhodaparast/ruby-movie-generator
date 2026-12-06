
require "test_helper"
require "tmpdir"

class TrailerGeneratorTest < ActiveSupport::TestCase
  setup do
    @output_dir = Dir.mktmpdir("trailers")
  end

  teardown do
    FileUtils.remove_entry(@output_dir) if
      @output_dir && Dir.exist?(@output_dir)
  end

  def build_generator(seed: "123456789", index: 1, title: "Midnight Run")
    generator = TrailerGenerator.new(
      seed: seed,
      index: index,
      title: title
    )

    generator.instance_variable_set(:@output_dir, Pathname.new(@output_dir))

    generator.define_singleton_method(:generate_video) do |_source, _duration, output_path|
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


  test "existing trailer is not generated again" do
  generator = build_generator
  generation_count = 0

  generator.define_singleton_method(:generate_video) do |_source, _duration, output_path|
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

  test "raises error when seed is empty" do
  generator = build_generator(seed: "")

  error = assert_raises(ArgumentError) do
    generator.call
  end

  assert_equal "Seed cannot be empty", error.message
end

test "raises error when index is not positive" do
  generator = build_generator(index: 0)

  error = assert_raises(ArgumentError) do
    generator.call
  end

  assert_equal "Index must be positive", error.message
end

test "raises error when title is empty" do
  generator = build_generator(title: "")

  error = assert_raises(ArgumentError) do
    generator.call
  end

  assert_equal "Title cannot be empty", error.message
end
test "raises error when no source videos are available" do
  generator = build_generator

  generator.instance_variable_set(
    :@source_dir,
    Pathname.new(File.join(@output_dir, "missing_sources"))
  )

  error = assert_raises(TrailerGenerator::GenerationError) do
    generator.call
  end

  assert_equal "No source videos found", error.message
end
test "raises error when font file is missing" do
  generator = build_generator

  generator.instance_variable_set(
    :@font_path,
    Pathname.new(File.join(@output_dir, "missing-font.ttf"))
  )

  error = assert_raises(TrailerGenerator::GenerationError) do
    generator.call
  end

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

    [ "", "simulated FFmpeg error", status ]
  end

  error = assert_raises(TrailerGenerator::GenerationError) do
    generator.call
  end

  assert_includes error.message, "simulated FFmpeg error"

  output_files = Dir.glob(File.join(@output_dir, "*.mp4"))
  assert_empty output_files
ensure
  Open3.define_singleton_method(:capture3, original_capture3)
end
end
