class Lowpowerbar < Formula
  desc "Battery status and Low Power Mode switch for the menu bar"
  homepage "https://github.com/Retromadee/LowPowerBar"
  url "https://github.com/Retromadee/LowPowerBar/archive/refs/tags/v1.4.1.tar.gz"
  sha256 "bfe63581deeb7eb90fcae80e37537ead99a2dd42c10201689d3b177822c22197"
  license "MIT"

  depends_on macos: :ventura

  def install
    system "swiftc", "-O", "Sources/LowPowerBar/main.swift", "-o", "lowpowerbar"
    bin.install "lowpowerbar"
  end

  service do
    run opt_bin/"lowpowerbar"
    keep_alive successful_exit: false
    process_type :interactive
  end

  def caveats
    <<~EOS
      Start Low Power Bar now and at every login:
        brew services start lowpowerbar
      On first launch it asks for your password once, to allow `pmset lowpowermode` only.
    EOS
  end

  test do
    assert_predicate bin/"lowpowerbar", :executable?
  end
end
