class Lowpowerbar < Formula
  desc "Battery status and Low Power Mode switch for the menu bar"
  homepage "https://github.com/Retromadee/LowPowerBar"
  url "https://github.com/Retromadee/LowPowerBar/archive/refs/tags/v1.4.0.tar.gz"
  sha256 "d70ed6cdbe6e62d36205246961cd655c0b02d8e15a88332f33f23d567a0404ac"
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
