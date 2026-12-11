class Lowpowerbar < Formula
  desc "Battery status and Low Power Mode switch for the menu bar"
  homepage "https://github.com/Retromadee/LowPowerBar"
  url "https://github.com/Retromadee/LowPowerBar/archive/refs/tags/v1.2.0.tar.gz"
  sha256 "30ee6a39c2a109dd13cb44a13b2c46d4166bc473450093757dfe5995ef934f43"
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
