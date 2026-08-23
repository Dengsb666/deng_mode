pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Fk
import Fk.Components.Common
import LunarLtk
import LunarLtk.Components
import LunarLtk.Pages.Popups

GraphicsBox {
  id: root

  property var generals: []
  property var my_selected: []
  property var ur_selected: []
  property int active_player_id: -1
  property int selectedItem: -1
  property int friend_recommend: -1
  property int friend_not_determ: -1
  property string prompt: ""
  readonly property bool active: Cpp.self.id === active_player_id

  title.text: Ltk.processPrompt(prompt)
  width: 620
  height: 410

  Text {
    anchors.top: root.title.bottom
    anchors.topMargin: 5
    anchors.horizontalCenter: parent.horizontalCenter
    color: "#e8d8a8"
    text: root.active ? "轮到你抓将：选择一名武将并点击确认" : "轮到队友抓将：你可以点击武将进行推荐，不能替队友确认"
    font.pixelSize: 16
  }

  Flickable {
    id: cardArea
    anchors.top: root.title.bottom
    anchors.topMargin: 35
    anchors.bottom: buttonArea.top
    width: 600
    anchors.horizontalCenter: parent.horizontalCenter
    contentHeight: generalGrid.implicitHeight
    clip: true
    flickableDirection: Flickable.VerticalFlick
    ScrollBar.vertical: ScrollBar {}

    GridLayout {
      id: generalGrid
      columns: 6
      width: parent.width
      columnSpacing: 8
      rowSpacing: 8

      Repeater {
        model: root.generals
        delegate: GeneralCardItem {
          required property string modelData
          required property int index
          dataModel: Ltk.createGeneralCardModel(modelData)
          selectable: !root.my_selected.includes(index) && !root.ur_selected.includes(index)
          chosenInBox: root.selectedItem === index

          onClicked: {
            if (root.active) {
              if (!selectable) return
              root.selectedItem = root.selectedItem === index ? -1 : index
              ClientInstance.notifyServer("PushRequest", "updatemini,preselect," + root.selectedItem)
            } else {
              if (!selectable) return
              if (root.friend_recommend === index) root.friend_recommend = -1
              else root.friend_recommend = index
              ClientInstance.notifyServer("PushRequest", "updatemini,recommend," + root.friend_recommend)
            }
          }

          onRightClicked: root.parent.showInfoPopup(
            Qt.createComponent("LunarLtk.Pages.InfoPopups", "GeneralDetail"),
            { generals: [modelData] })

          Image {
            source: AppPath + "/packages/gamemode/image/determ.png"
            visible: root.my_selected.includes(index)
            anchors.horizontalCenter: parent.horizontalCenter
            y: 90
            scale: 0.75
          }
          Image {
            source: AppPath + "/packages/gamemode/image/not_determ.png"
            visible: root.friend_not_determ === index
            anchors.horizontalCenter: parent.horizontalCenter
            y: 90
            scale: 0.75
          }
          Image {
            source: AppPath + "/packages/gamemode/image/recommend2.png"
            visible: root.friend_recommend === index
            anchors.horizontalCenter: parent.horizontalCenter
            y: 90
            scale: 0.75
          }
        }
      }
    }
  }

  Item {
    id: buttonArea
    anchors.bottom: parent.bottom
    anchors.horizontalCenter: parent.horizontalCenter
    width: parent.width
    height: 45

    MetroButton {
      anchors.horizontalCenter: parent.horizontalCenter
      width: 140
      text: Lua.tr("OK")
      visible: root.active
      enabled: root.selectedItem >= 0
      onClicked: {
        close()
        roomScene.state = "notactive"
        ClientInstance.notifyServer("PushRequest", "updatemini,select," + root.selectedItem)
        ClientInstance.replyToServer("", {
          ids: [root.selectedItem],
          generals: [root.generals[root.selectedItem]],
        })
      }
    }

    Text {
      anchors.centerIn: parent
      visible: !root.active
      color: "#d0d0d0"
      text: "等待队友确认"
      font.pixelSize: 18
    }
  }

  function loadData(data) {
    root.generals = data.generals
    root.my_selected = data.my_selected || []
    root.ur_selected = data.ur_selected || []
    root.active_player_id = data.active_player_id
    root.prompt = data.prompt || ""
  }

  function updateData(data) {
    const type = data[0]
    const value = data[1] === undefined ? -1 : Number(data[1])
    if (type === "preselect") root.friend_not_determ = value
    else if (type === "recommend") root.friend_recommend = value
    else if (type === "select") root.friend_not_determ = -1
  }
}
