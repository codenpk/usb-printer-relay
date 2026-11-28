class UsbPrinterRelay < Formula
  desc "Share a USB printer connected to your Mac with iPhones and iPads (AirPrint)"
  homepage "https://github.com/codenpk/usb-printer-relay"
  url "https://github.com/codenpk/usb-printer-relay/releases/download/v1.2.0/usb-printer-relay-1.2.0.zip"
  sha256 "ef35d060d01045367157e831dafef897b6c5f897f96448572b1fb20660c9b0cc"
  license "MIT"

  depends_on :macos

  def install
    libexec.install Dir["*"]
    bin.install_symlink libexec/"usb-printer-relay"
  end

  def caveats
    <<~EOS
      Try it first (nothing is installed):  usb-printer-relay test
      Install and start at login:           usb-printer-relay install
      Health check:                         usb-printer-relay doctor QUEUE
    EOS
  end

  test do
    assert_match version.to_s, shell_output("#{bin}/usb-printer-relay version")
  end
end
