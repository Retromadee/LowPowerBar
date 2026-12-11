cask "lowpowerbar" do
  version "1.4.0"
  sha256 "4186061b0f0f8e994b9c89e6245f8b86dfaabf8ad3bd9b2619fa030f78997a38"

  url "https://github.com/Retromadee/LowPowerBar/releases/download/v#{version}/LowPowerBar-#{version}.dmg"
  name "Low Power Bar"
  desc "Battery status and Low Power Mode switch for the menu bar"
  homepage "https://github.com/Retromadee/LowPowerBar"

  depends_on macos: ">= :ventura"

  auto_updates true

  app "LowPowerBar.app"

  uninstall quit: "io.github.retromadee.lowpowerbar"

  zap trash: "~/Library/Preferences/io.github.retromadee.lowpowerbar.plist"

  caveats <<~EOS
    Low Power Bar is not notarized. If macOS blocks it on first open, go to
    System Settings › Privacy & Security and click "Open Anyway".
    To remove its permission rule, use Uninstall… in its menu before uninstalling.
  EOS
end
