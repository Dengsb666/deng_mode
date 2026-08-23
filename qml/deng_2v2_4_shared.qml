pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Fk
import Fk.Components.Common
import LunarLtk
import LunarLtk.Components
import LunarLtk.Pages.Popups

GraphicsBox {
  id: root

  property var generals: []
  property int selected: -1
  property int recommendToFriend: -1
  property int friendRecommend: -1
  property int friendPreselect: -1
  property int friendSelected: -1

  width: Math.min(950, 70 + 108 * generals.length)
  height: 300
  title.text: "本队共享武将池（座次%1）：请选择自己的武将"
    .arg(Lua.tr("seat#" + roomScene.getPhoto(Cpp.self.id).seatNumber))

  RowLayout {
    id: cardView
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: root.title.bottom
    anchors.bottom: buttonArea.top
    anchors.margins: 18
    spacing: 8

    Repeater {
      model: root.generals

      GeneralCardItem {
        id: generalCard
        required property string modelData
        required property int index
        dataModel: Ltk.createGeneralCardModel(modelData)
        selectable: root.friendSelected !== index
        chosenInBox: root.selected === index
        selected: root.selected === index

        onClicked: {
          if (!selectable) return
          root.selected = root.selected === index ? -1 : index
          ClientInstance.notifyServer("PushRequest", "updatemini,preselect," + root.selected)
        }

        onRightClicked: root.parent.showInfoPopup(
          Qt.createComponent("LunarLtk.Pages.InfoPopups", "GeneralDetail"),
          { generals: [modelData] })

        Image {
          source: AppPath + "/packages/gamemode/image/determ.png"
          visible: root.friendSelected === generalCard.index
          anchors.horizontalCenter: parent.horizontalCenter
          y: 90
          scale: 0.75
        }
        Image {
          source: AppPath + "/packages/gamemode/image/not_determ.png"
          visible: root.friendPreselect === generalCard.index
          anchors.horizontalCenter: parent.horizontalCenter
          y: 90
          scale: 0.75
        }
        Image {
          source: AppPath + "/packages/gamemode/image/recommend.png"
          visible: root.friendRecommend === generalCard.index
          anchors.horizontalCenter: parent.horizontalCenter
          y: 90
          scale: 0.75
        }
        Image {
          source: AppPath + "/packages/gamemode/image/recommend2.png"
          visible: root.recommendToFriend === generalCard.index
          anchors.horizontalCenter: parent.horizontalCenter
          y: 72
          scale: 0.65
        }
      }
    }
  }

  Item {
    id: buttonArea
    anchors.bottom: parent.bottom
    width: parent.width
    height: 48

    Row {
      anchors.centerIn: parent
      spacing: 12

      MetroButton {
        width: 150
        text: root.recommendToFriend === root.selected ? "取消推荐" : "推荐给队友"
        enabled: root.selected >= 0
        onClicked: {
          if (root.recommendToFriend === root.selected) root.recommendToFriend = -1
          else root.recommendToFriend = root.selected
          ClientInstance.notifyServer("PushRequest", "updatemini,recommend," + root.recommendToFriend)
        }
      }

      MetroButton {
        width: 130
        text: Lua.tr("Fight")
        enabled: root.selected >= 0 && root.selected !== root.friendSelected
        onClicked: {
          close()
          roomScene.state = "notactive"
          ClientInstance.notifyServer("PushRequest", "updatemini,select," + root.selected)
          ClientInstance.replyToServer("", root.generals[root.selected])
        }
      }

      MetroButton {
        width: 130
        text: Lua.tr("Show General Detail")
        enabled: root.selected >= 0
        onClicked: root.parent.showInfoPopup(
          Qt.createComponent("LunarLtk.Pages.InfoPopups", "GeneralDetail"),
          { generals: [root.generals[root.selected]] })
      }
    }
  }

  function loadData(data) {
    root.generals = data.generals
  }

  function updateData(data) {
    const type = data[0]
    const value = data[1] === undefined ? -1 : Number(data[1])
    if (type === "preselect") {
      root.friendPreselect = value
    } else if (type === "select") {
      root.friendPreselect = -1
      root.friendRecommend = -1
      root.friendSelected = value
      if (root.selected === value) {
        root.selected = -1
        ClientInstance.notifyServer("PushRequest", "updatemini,preselect,-1")
      }
    } else if (type === "recommend") {
      root.friendRecommend = value
    }
  }
}
