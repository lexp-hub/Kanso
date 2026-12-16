import QtQuick

Item {
    id: container
    default property alias content: contentSource.data

    Item {
        id: contentSource
        anchors.fill: parent
    }

    NumberAnimation {
        id: viewTransitionAnimation
        target: contentSource
        property: "opacity"
        from: 0.0
        to: 1.0
        duration: KansoMotion.durationCrossFade
        easing.type: Easing.OutQuad
    }

    function triggerTransition() {
        viewTransitionAnimation.restart();
    }
}
