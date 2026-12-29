import QtQuick 2.12
import QtQuick.Controls 2.5
import QtQuick.Layouts 1.3
import App.Theme 1.0
import App.Icons 1.0
import App.Components 1.0
import App.Controllers 1.0

Control {
    id: page
    property SystemController controller

    function noticeIcon(name) {
        switch (name) {
        case "battery": return Icons.battery
        case "person": return Icons.person
        case "lock": return Icons.lock
        case "info": return Icons.info
        default: return Icons.warning
        }
    }

    function noticeAccent(name) {
        switch (name) {
        case "danger": return Theme.colors.danger
        case "success": return Theme.colors.success
        case "muted": return Theme.colors.iconMuted
        default: return Theme.colors.accent
        }
    }



    contentItem: Flickable {
        clip: true
        anchors.fill: parent
        contentWidth: column.width
        contentHeight: column.height

        Control {
            width: page.width
            padding: 30
            topPadding: 20
            bottomPadding: 20

            contentItem: ColumnLayout {
                id: column
                spacing: Theme.metrics.spacing

                Text { text: "Notifications"; Layout.fillWidth: true;  color: Theme.colors.textPrimary; font.family: Theme.typography.family; font.pixelSize: 30; font.weight: Theme.typography.weightBold }

                VehicleNotifications {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.max(360, page.height - 120)
                }
            }
        }
    }
}
