cask "lowpowerbar" do
  version "1.0.0"
  sha256 "03a14e8067933b807b2ee1cd7f835f2c330d4c5cdb988d5420d8ec5dc9fab26a"

  url "https://github.com/Retromadee/LowPowerBar/releases/download/v#{version}/LowPowerBar-#{version}.dmg"
  name "Low Power Bar"
  desc "Menu bar switch for macOS Low Power Mode"
  homepage "https://github.com/Retromadee/LowPowerBar"

  depends_on macos: ">= :ventura"

  app "LowPowerBar.app"

  uninstall quit: "io.github.retromadee.lowpowerbar"

  zap trash: "~/Library/Preferences/io.github.retromadee.lowpowerbar.plist"

  caveats <<~EOS
    Low Power Bar is not notarized. If macOS blocks it on first open, go to
    System Settings › Privacy & Security and click "Open Anyway".
    To remove its permission rule, use Uninstall… in its menu before uninstalling.
  EOS
end
