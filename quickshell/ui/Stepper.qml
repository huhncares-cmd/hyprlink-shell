import QtQuick
import QtQuick.Layouts
import qs

// A small number between two arrows.
RowLayout {
    id: stepper
    property int value: 1
    property int from: 1
    property int to: 10
    signal moved(int value)
    spacing: 2

    IconButton { icon: "chevron_left"; size: 32; enabled: stepper.value > stepper.from; onClicked: stepper.moved(stepper.value - 1) }
    UiText { Layout.preferredWidth: 22; horizontalAlignment: Text.AlignHCenter; text: String(stepper.value); strong: true }
    IconButton { icon: "chevron_right"; size: 32; enabled: stepper.value < stepper.to; onClicked: stepper.moved(stepper.value + 1) }
}
