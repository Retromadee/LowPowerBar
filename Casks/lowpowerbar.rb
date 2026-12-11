cask "lowpowerbar" do
  version "1.1.0"
  sha256 "e94e7aa38c4006ebe7e48fa3b64ec14a3c4236ec588f910bdac66eec955f444e"

  url "https://github.com/Retromadee/LowPowerBar/releases/download/v#{version}/LowPowerBar-#{version}.dmg"
  name "Low Power Bar"
  desc "Battery status and Low Power Mode switch for the menu bar"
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
