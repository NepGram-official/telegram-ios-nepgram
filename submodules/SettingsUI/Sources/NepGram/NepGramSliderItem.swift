import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import TelegramPresentationData
import ItemListUI

/// NepGram's settings row with a title, a live value label and a real `UISlider` — the snow speed and
/// rotation controls (the user asked for sliders instead of the cycling buttons).
///
/// The value is committed on every change (the overlay re-reads its `UserDefaults` keys live), while the
/// label is updated by the node itself, so dragging never re-renders the list under the finger.
public final class NepGramSliderItem: ListViewItem, ItemListItem {
    let presentationData: ItemListPresentationData
    let title: String
    let value: Double
    let minimumValue: Double
    let maximumValue: Double
    /// Appended to the "%.1f" value, e.g. "×" for the speed ("1.5×").
    let valueSuffix: String
    public let sectionId: ItemListSectionId
    let style: ItemListStyle
    let updated: (Double) -> Void

    public init(presentationData: ItemListPresentationData, title: String, value: Double, minimumValue: Double, maximumValue: Double, valueSuffix: String = "", sectionId: ItemListSectionId, style: ItemListStyle = .blocks, updated: @escaping (Double) -> Void) {
        self.presentationData = presentationData
        self.title = title
        self.value = value
        self.minimumValue = minimumValue
        self.maximumValue = maximumValue
        self.valueSuffix = valueSuffix
        self.sectionId = sectionId
        self.style = style
        self.updated = updated
    }

    public func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        async {
            let node = NepGramSliderItemNode()
            let (layout, apply) = node.asyncLayout()(self, params, itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self)))

            node.contentSize = layout.contentSize
            node.insets = layout.insets

            Queue.mainQueue().async {
                completion(node, {
                    return (nil, { _ in apply() })
                })
            }
        }
    }

    public func updateNode(async: @escaping (@escaping () -> Void) -> Void, node: @escaping () -> ListViewItemNode, params: ListViewItemLayoutParams, neighbors: ListViewItemNeighbors, animation: ListViewItemUpdateAnimation, completion: @escaping (ListViewItemNodeLayout, @escaping (ListViewItemApply) -> Void) -> Void) {
        Queue.mainQueue().async {
            guard let nodeValue = node() as? NepGramSliderItemNode else {
                assertionFailure()
                return
            }

            let makeLayout = nodeValue.asyncLayout()

            async {
                let (layout, apply) = makeLayout(self, params, itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self)))
                Queue.mainQueue().async {
                    completion(layout, { _ in
                        apply()
                    })
                }
            }
        }
    }
}

public final class NepGramSliderItemNode: ListViewItemNode, ItemListItemNode {
    private let titleLabel = UILabel()
    private let valueLabel = UILabel()
    private let slider = UISlider()

    private var item: NepGramSliderItem?

    public var tag: ItemListItemTag? {
        return nil
    }

    public init() {
        super.init(layerBacked: false)
    }

    override public func didLoad() {
        super.didLoad()

        self.titleLabel.font = Font.regular(17.0)
        self.valueLabel.font = Font.regular(15.0)
        self.valueLabel.textAlignment = .right

        self.slider.addTarget(self, action: #selector(self.sliderChanged(_:)), for: .valueChanged)

        self.view.addSubview(self.titleLabel)
        self.view.addSubview(self.valueLabel)
        self.view.addSubview(self.slider)
    }

    public func asyncLayout() -> (_ item: NepGramSliderItem, _ params: ListViewItemLayoutParams, _ neighbors: ItemListNeighbors) -> (ListViewItemNodeLayout, () -> Void) {
        return { [weak self] item, params, neighbors in
            let leftInset: CGFloat = 15.0
            let rightInset: CGFloat = 15.0
            let topInset: CGFloat = 10.0
            let titleHeight: CGFloat = ceil(item.presentationData.fontSize.itemListBaseFontSize)
            let spacing: CGFloat = 6.0
            let sliderHeight: CGFloat = 30.0
            let bottomInset: CGFloat = 10.0
            let valueWidth: CGFloat = 64.0

            let insets = itemListNeighborsGroupedInsets(neighbors, params)

            let contentSize = CGSize(width: params.width, height: topInset + titleHeight + spacing + sliderHeight + bottomInset)
            let layout = ListViewItemNodeLayout(contentSize: contentSize, insets: insets)

            return (layout, {
                if let strongSelf = self {
                    strongSelf.item = item

                    let contentX = params.leftInset
                    let contentWidth = params.width - params.leftInset - params.rightInset

                    strongSelf.titleLabel.text = item.title
                    strongSelf.titleLabel.textColor = item.presentationData.theme.list.itemPrimaryTextColor
                    strongSelf.valueLabel.text = String(format: "%.1f%@", item.value, item.valueSuffix)
                    strongSelf.valueLabel.textColor = item.presentationData.theme.list.itemSecondaryTextColor

                    strongSelf.slider.minimumValue = Float(item.minimumValue)
                    strongSelf.slider.maximumValue = Float(item.maximumValue)
                    strongSelf.slider.value = Float(item.value)
                    strongSelf.slider.minimumTrackTintColor = item.presentationData.theme.list.itemAccentColor
                    strongSelf.slider.maximumTrackTintColor = item.presentationData.theme.list.itemPlainSeparatorColor

                    strongSelf.titleLabel.frame = CGRect(x: contentX + leftInset, y: topInset, width: contentWidth - leftInset - rightInset - valueWidth - 8.0, height: titleHeight)
                    strongSelf.valueLabel.frame = CGRect(x: contentX + contentWidth - rightInset - valueWidth, y: topInset, width: valueWidth, height: titleHeight)
                    strongSelf.slider.frame = CGRect(x: contentX + leftInset, y: topInset + titleHeight + spacing, width: contentWidth - leftInset - rightInset, height: sliderHeight)
                }
            })
        }
    }

    @objc private func sliderChanged(_ sender: UISlider) {
        guard let item = self.item else {
            return
        }
        // Snap to tenths so the stored value matches what the label shows.
        let value = (Double(sender.value) * 10.0).rounded() / 10.0
        sender.value = Float(value)
        self.valueLabel.text = String(format: "%.1f%@", value, item.valueSuffix)
        item.updated(value)
    }
}
