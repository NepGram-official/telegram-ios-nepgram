import Foundation
import UIKit
import PhotosUI
import AVFoundation
import SwiftSignalKit
import Display
import TelegramCore
import AccountContext
import EntityKeyboard
import MediaEditor
import StickerPickerScreen

/// The sources for NepGram's snow particles the user picks by hand: a photo from the library, or a
/// sticker / GIF from their own Telegram sticker packs and recent GIFs (the same picker the composer
/// uses, GIF tab included). Everything is flattened to a small JPEG/PNG blob in `UserDefaults`
/// (`nepgram.snowPhoto` / `nepgram.snowSticker`) so the emitter needs no network at render time.
public enum NepGramSnowPickers {
    // MARK: - Photo

    public static func pickPhoto(from presenter: UIViewController, completion: @escaping (Bool) -> Void) {
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = 1
        let picker = PHPickerViewController(configuration: configuration)
        let session = PhotoPickSession(completion: completion)
        picker.delegate = session
        PhotoPickSession.active = session
        presenter.present(picker, animated: true)
    }

    private final class PhotoPickSession: NSObject, PHPickerViewControllerDelegate {
        static var active: PhotoPickSession?
        private let completion: (Bool) -> Void

        init(completion: @escaping (Bool) -> Void) {
            self.completion = completion
            super.init()
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            PhotoPickSession.active = nil
            guard let provider = results.first?.itemProvider, provider.canLoadObject(ofClass: UIImage.self) else {
                self.completion(false)
                return
            }
            provider.loadObject(ofClass: UIImage.self) { object, _ in
                DispatchQueue.main.async {
                    if let image = object as? UIImage, let data = particleData(from: image) {
                        UserDefaults.standard.set(data, forKey: "nepgram.snowPhoto")
                        self.completion(true)
                    } else {
                        self.completion(false)
                    }
                }
            }
        }
    }

    // MARK: - Sticker / GIF

    /// Opens the composer's sticker picker (emoji, stickers and GIFs from the account's own packs and
    /// recents) and stores the chosen picture as the falling particle.
    public static func pickSticker(context: AccountContext, from presenter: ViewController, completion: @escaping (Bool) -> Void) {
        let emojiItems = EmojiPagerContentComponent.emojiInputData(
            context: context,
            animationCache: context.animationCache,
            animationRenderer: context.animationRenderer,
            isStandalone: false,
            subject: .emoji,
            hasTrending: true,
            topReactionItems: [],
            areUnicodeEmojiEnabled: true,
            areCustomEmojiEnabled: true,
            chatPeerId: context.account.peerId,
            hasSearch: true,
            forceHasPremium: true
        )
        let stickerItems = EmojiPagerContentComponent.stickerInputData(
            context: context,
            animationCache: context.animationCache,
            animationRenderer: context.animationRenderer,
            stickerNamespaces: [Namespaces.ItemCollection.CloudStickerPacks],
            stickerOrderedItemListCollectionIds: [Namespaces.OrderedItemList.CloudSavedStickers, Namespaces.OrderedItemList.CloudRecentStickers, Namespaces.OrderedItemList.CloudAllPremiumStickers],
            chatPeerId: context.account.peerId,
            hasSearch: true,
            hasTrending: true,
            forceHasPremium: true
        )
        let inputSignal = combineLatest(queue: .mainQueue(), emojiItems, stickerItems)
        |> map { emoji, stickers -> StickerPickerInput in
            return StickerPickerInputData(emoji: emoji, stickers: stickers, gifs: nil)
        }

        let controller = StickerPickerScreen(context: context, inputData: inputSignal, expanded: true, hasGifs: true, hasInteractiveStickers: false)
        let session = StickerPickSession(context: context, completion: completion)
        StickerPickSession.active = session
        controller.completion = { content in
            guard let content else {
                return true
            }
            session.handle(content)
            return true
        }
        presenter.present(controller)
    }

    private final class StickerPickSession {
        static var active: StickerPickSession?
        private let context: AccountContext
        private let completion: (Bool) -> Void

        init(context: AccountContext, completion: @escaping (Bool) -> Void) {
            self.context = context
            self.completion = completion
        }

        func handle(_ content: DrawingStickerEntity.Content) {
            switch content {
            case let .file(file, _):
                self.store(file.media)
            case let .video(media):
                self.store(media)
            case let .image(image, _):
                self.finish(with: image)
            case let .animatedImage(_, image):
                self.finish(with: image)
            default:
                StickerPickSession.active = nil
                self.completion(false)
            }
        }

        private func store(_ media: TelegramMediaFile) {
            // The sticker's own bytes first (a webp/png sticker or an mp4 GIF), then its uploaded
            // thumbnail, which exists even for Lottie (.tgs) stickers the decoder can't read.
            var resources: [MediaResource] = [media.resource]
            if let preview = media.previewRepresentations.first {
                resources.append(preview.resource)
            }
            let context = self.context
            let _ = (decodeResource(resources, index: 0, media: media, context: context)
            |> deliverOnMainQueue).start(next: { [weak self] image in
                guard let self else {
                    return
                }
                if let image, let data = particleData(from: image) {
                    UserDefaults.standard.set(data, forKey: "nepgram.snowPhoto")
                    StickerPickSession.active = nil
                    self.completion(true)
                } else {
                    StickerPickSession.active = nil
                    self.completion(false)
                }
            })
        }

        private func finish(with image: UIImage) {
            StickerPickSession.active = nil
            if let data = particleData(from: image) {
                UserDefaults.standard.set(data, forKey: "nepgram.snowPhoto")
                self.completion(true)
            } else {
                self.completion(false)
            }
        }
    }

    // MARK: - Decoding helpers

    /// Fetches and decodes one resource, falling through to the next one when it holds nothing readable.
    private static func decodeResource(_ resources: [MediaResource], index: Int, media: TelegramMediaFile, context: AccountContext) -> Signal<UIImage?, NoError> {
        guard index < resources.count else {
            return .single(nil)
        }
        let resource = resources[index]
        let mediaBox = context.account.postbox.mediaBox
        let fetch = fetchedMediaResource(mediaBox: mediaBox, userLocation: .other, userContentType: .file, reference: .media(media: .standalone(media: media), resource: resource), statsCategory: .generic).start()
        return mediaBox.resourceData(resource)
        |> filter { $0.complete }
        |> take(1)
        |> map { result -> UIImage? in
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: result.path)) else {
                return nil
            }
            if let image = UIImage(data: data) {
                return image
            }
            return videoFirstFrame(path: result.path)
        }
        |> timeout(30.0, queue: Queue.mainQueue(), alternate: .single(nil))
        |> afterCompleted {
            fetch.dispose()
        }
        |> mapToSignal { image -> Signal<UIImage?, NoError> in
            if let image {
                return .single(image)
            }
            return decodeResource(resources, index: index + 1, media: media, context: context)
        }
    }

    /// The first frame of an mp4/gif video resource — what Telegram's GIF tab hands back.
    private static func videoFirstFrame(path: String) -> UIImage? {
        let asset = AVURLAsset(url: URL(fileURLWithPath: path))
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 512.0, height: 512.0)
        guard let cgImage = try? generator.copyCGImage(at: CMTime(value: 1, timescale: 30), actualTime: nil) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }
}

/// Downscales a picked picture to a particle-sized square JPEG (the emitter draws it small, so a few
/// dozen kilobytes is plenty and the settings storage stays light).
func particleData(from image: UIImage) -> Data? {
    let maxSide: CGFloat = 400.0
    let size = image.size
    let longest = max(size.width, size.height)
    var target = size
    if longest > maxSide, longest > 0.0 {
        let scale = maxSide / longest
        target = CGSize(width: max(1.0, floor(size.width * scale)), height: max(1.0, floor(size.height * scale)))
    } else {
        target = CGSize(width: max(1.0, floor(size.width)), height: max(1.0, floor(size.height)))
    }
    let renderer = UIGraphicsImageRenderer(size: target)
    let resized = renderer.image { _ in
        image.draw(in: CGRect(origin: .zero, size: target))
    }
    if let data = resized.jpegData(compressionQuality: 0.9) {
        return data
    }
    return resized.pngData()
}
