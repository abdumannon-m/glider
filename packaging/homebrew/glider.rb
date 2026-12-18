cask "glider" do
  version "1.0.0"
  sha256 :no_check # Update with SHA256SUMS value when publishing to a tap

  url "https://github.com/abdumannon-m/glider/releases/download/v#{version}/Glider-macOS.dmg"
  name "Glider"
  desc "Pure-Swift open-source voice-first macOS assistant (alternative to Skydive)"
  homepage "https://abdumannon-m.github.io/glider/"

  depends_on macos: ">= :sonoma"

  app "Glider.app"

  zap trash: [
    "~/Library/Application Support/Glider",
    "~/Library/Preferences/app.glider.Glider.plist",
  ]
end
