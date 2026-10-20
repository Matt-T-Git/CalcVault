import AVFoundation
import MediaPlayer
import UIKit

/// Reads and sets the hardware output volume.
///
/// `AVPlayer.volume` only scales against the device level, so a quiet ringer still sounds quiet
/// at "max". System volume is writeable through the slider inside `MPVolumeView`.
@MainActor
enum SystemVolume {
    private static let volumeView = MPVolumeView(frame: CGRect(x: -1000, y: 0, width: 1, height: 1))

    static var level: Float {
        AVAudioSession.sharedInstance().outputVolume
    }

    static func setLevel(_ value: Float) {
        let clamped = min(max(value, 0), 1)
        if volumeView.superview == nil {
            UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
                .first { $0.isKeyWindow }
                .map { $0.addSubview(volumeView) }
        }
        guard let slider = volumeView.subviews.first(where: { $0 is UISlider }) as? UISlider else {
            return
        }
        slider.value = clamped
    }
}
