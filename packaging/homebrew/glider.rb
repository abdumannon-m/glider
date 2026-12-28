cask "glider" do
  version "1.2.0"
  sha256 "09544d328aedf2845f21eecaa76383dc9fdfb1858260f7cabe689f9aa83d344c"

  url "https://github.com/abdumannon-m/glider/releases/download/v#{version}/Glider-macOS.dmg"
  name "Glider"
  desc "Open-source voice control for macOS"
  homepage "https://abdumannon-m.github.io/glider/"

  depends_on arch: :arm64
  depends_on macos: ">= :sonoma"

  app "Glider.app"

  zap trash: [
    "~/Library/Application Support/Glider",
    "~/Library/Preferences/app.glider.Glider.plist",
  ]
end
