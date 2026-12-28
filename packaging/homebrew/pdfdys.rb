# Cask du tap github.com/yoanbernabeu/homebrew-tap (fichier Casks/pdfdys.rb).
#   brew install yoanbernabeu/tap/pdfdys
# version et sha256 sont mis à jour par scripts/release.sh.
cask "pdfdys" do
  version "0.1.0"
  sha256 "0000000000000000000000000000000000000000000000000000000000000000"

  url "https://github.com/yoanbernabeu/PdfDys/releases/download/v#{version}/PdfDys-#{version}.zip"
  name "PdfDys"
  desc "Fill in worksheets (PDF, scans, photos), made for dyspraxic pupils"
  homepage "https://github.com/yoanbernabeu/PdfDys"

  livecheck do
    url :url
    strategy :github_latest
  end

  # The app updates itself from its home screen.
  auto_updates true
  depends_on macos: :sonoma

  app "PdfDys.app"

  # Self-signed, not notarized: clear the quarantine flag, as install.sh does.
  postflight_steps do
    run "/usr/bin/xattr",
        args:         ["-dr", "com.apple.quarantine", "{{appdir}}/PdfDys.app"],
        must_succeed: false
  end

  uninstall quit: "co.yoandev.PdfDys"

  # The pupil's work in ~/Library/Application Support/PdfDys is never zapped.
  zap trash: "~/Library/Preferences/co.yoandev.PdfDys.plist"
end
