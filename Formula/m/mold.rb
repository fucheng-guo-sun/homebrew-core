class Mold < Formula
  desc "Modern Linker"
  homepage "https://github.com/rui314/mold"
  url "https://github.com/rui314/mold/archive/refs/tags/v3.1.0.tar.gz"
  sha256 "316190e9f5cb3d022f530fd745da2f969d6fcbdc922c7fbd25416f0e608fb399"
  license "MIT"
  head "https://github.com/rui314/mold.git", branch: "main"

  # There can be a notable gap between when a version is tagged and a
  # corresponding release is created, so we check the "latest" release instead
  # of the Git tags.
  livecheck do
    url :stable
    strategy :github_latest
  end

  bottle do
    manifest_sha256 "e168ceaa80d268977acc6cca1ffac2c30e439d01b5c208a332c41c5535f47f0d"
    sha256 cellar: :any_skip_relocation, arm64_golden_gate: "d650eeb42f0dc200cab6b45134fa59f4445f27208842c8961b6a70d8f2bec84b"
    sha256 cellar: :any_skip_relocation, arm64_tahoe:       "c8f01cf08c344876a3ae42209d875f3f4f7f6c13d1484e7edaa25184e2f4321e"
    sha256 cellar: :any_skip_relocation, arm64_sequoia:     "701bf9b883b67b4b0bd3b795ee37db04f2ecb2e3dc532275927772a4b1443a58"
    sha256 cellar: :any,                 arm64_linux:       "444c4f996635d6365ddec4c6f5e89e5a541f9719c8d2f5bf2eff6e0034433662"
    sha256 cellar: :any,                 x86_64_linux:      "7de8c9ae501d39f5e454e07543ecd6b4925b426730e03b648a5a79c638e43717"
  end

  on_macos do
    depends_on "rust" => [:build, :test]
  end

  on_linux do
    depends_on "rust" => :build
    depends_on "zlib-ng-compat"

    # Some arch-aarch64-* tests depend on Clang. For instance:
    # https://github.com/rui314/mold/blob/v3.1.0/tests/elf/arch-aarch64-tlsle-ldst.sh#L121
    on_arm do
      depends_on "llvm" => :test
    end
  end

  deny_network_access!

  def fetch
    system "cargo", "fetch", *std_cargo_fetch_args
  end

  def install
    # Keep Homebrew's search paths out of the embedded `mold-wrapper.so`.
    if !OS.mac? && (rpaths = ENV.delete("HOMEBREW_RPATH_PATHS"))
      ENV.append_to_rustflags "-C link-arg=-Wl,-rpath,#{rpaths}"
    end

    system "cargo", "install", *std_cargo_args(path: "cli")
    with_env(
      PREFIX:     prefix,
      LIBEXECDIR: libexec,
      MANDIR:     man,
      DOCDIR:     doc,
    ) do
      system "./install-mold.sh"
    end

    mkdir_p "tests/src"
    cp "cli/integration.rs", "tests/src/main.rs"
    inreplace "tests/src/main.rs" do |s|
      s.gsub! 'env!("CARGO_MANIFEST_DIR")', '"../cli"'
      s.gsub! 'env!("CARGO_BIN_EXE_mold")', '"../mold"'
    end
    system "cargo", "install", *std_cargo_args(path: "tests", root: buildpath)
    libexec.install "bin/mold-tests"
    pkgshare.install "tests"
  end

  test do
    (testpath/"test.c").write <<~C
      int main(void) { return 0; }
    C

    linker_flag = case ENV.compiler
    when /^gcc(-(\d|10|11))?$/ then "-B#{libexec}/mold"
    when :clang, /^gcc-\d{2,}$/ then "-fuse-ld=mold"
    else odie "unexpected compiler"
    end

    system ENV.cc, linker_flag, "test.c"
    system "./a.out"

    cp_r pkgshare/"tests", testpath
    # The runner creates `mold-test/` beside the resolved linker.
    cp bin/"mold", testpath

    patterns = []
    if OS.mac?
      # Avoid mixing macOS and iOS Simulator SDK headers.
      ENV.delete "CPATH"

      # The full test suite may not finish within five minutes,
      # so we select a representative subset instead.
      if MacOS.version < :golden_gate
        patterns = %w[
          adhoc-codesign archive dead-strip dylib framework
          hello lto objc rpath rust
        ]
      else
        skipped = [
          # LLDB may require interactive authorization to launch processes.
          "debuginfo",
          "relocatable-debuginfo",

          # Cannot nest `sandbox-exec` inside Homebrew's sandbox.
          "search-path-warnings",
        ]
        skipped.each { |name| rm testpath/"tests/macho/#{name}.sh" }
      end
    end

    mkdir "mold-test" do
      system libexec/"mold-tests", "--native", "-j", ENV.make_jobs, *patterns
    ensure
      # The test runner does not output failing test results,
      # so save them in the logs for inspection.
      results = testpath/"mold-test/out/test/results"
      cp_r results, logs if results.exist?
    end
  end
end
