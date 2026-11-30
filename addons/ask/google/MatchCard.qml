import QtQuick
import QtQuick.Shapes
import "../../../components"

// A match in the answer (see overview.js matchRoots), as Google's card:
// each team at its side, its crest over its name (and its record), the
// scores large toward the middle, between them where it's at, when and the
// league, and each team's goals under it.
Rectangle {
  id: card
  required property var answer
  required property var block
  readonly property var theme: answer.host.theme
  readonly property var match: block.kind === "match" ? block.modelData : ({})
  readonly property var teams: match.teams || []
  readonly property var scores: match.scores || []
  readonly property var goals: match.goals || []
  visible: block.kind === "match"
  width: parent.width
  height: visible ? body.implicitHeight + 32 : 0
  radius: 16
  color: theme.fill("raised")

  Column {
    id: body
    x: 16
    y: 16
    width: parent.width - 32
    spacing: 14
    // Each team at its side, its crest over its name, its score near it;
    // between the scores where it's at, when and the league.
    Item {
      width: parent.width
      height: 108
      // A team: its crest (a shield pulsing while it comes), its name under it.
      component Team: Column {
        property var team: ({})
        property string record: ""
        width: 120
        spacing: 8
        Item {
          anchors.horizontalCenter: parent.horizontalCenter
          width: 56
          height: 56
          Shape {
            id: shield
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            visible: opacity > 0.01
            // (None to come, the team without one: no shield either.)
            opacity: crest.ready || !crest.file ? 0 : 1
            Behavior on opacity { MotionAnimation { theme: card.theme; pace: "standard"; curve: "fade" } }
            ShapePath {
              strokeWidth: -1
              fillColor: card.theme.fill("strong")
              PathSvg { path: "M 28 2 L 50 9 L 48 31 Q 45.5 45.5 28 54 Q 10.5 45.5 8 31 L 6 9 Z" }
            }
            SequentialAnimation on scale {
              running: shield.visible && card.answer.active
              loops: Animation.Infinite
              NumberAnimation { from: 1; to: 0.9; duration: 750; easing.type: Easing.InOutSine }
              NumberAnimation { from: 0.9; to: 1; duration: 750; easing.type: Easing.InOutSine }
            }
          }
          Picture {
            id: crest
            anchors.fill: parent
            answer: card.answer
            placeholder: false
            file: parent.parent.team.crest || ""
            fillMode: Image.PreserveAspectFit
            sourceSize.width: 112
            sourceSize.height: 112
          }
        }
        Text {
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          text: parent.team.name || ""
          wrapMode: Text.Wrap
          maximumLineCount: 2
          elide: Text.ElideRight
          color: card.theme.text
          font.family: card.theme.textFontFamily
          font.pixelSize: card.theme.size.body
          font.weight: Font.Medium
        }
        Text {
          visible: !!parent.record
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          text: parent.record
          color: card.theme.secondary
          font.family: card.theme.textFontFamily
          font.pixelSize: card.theme.size.callout
        }
      }
      component Score: Text {
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: -10
        visible: card.scores.length === 2
        color: card.theme.text
        font.family: card.theme.textFontFamily
        font.pixelSize: card.theme.px(34)
        font.weight: Font.Medium
      }
      Team { id: home; anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; team: card.teams[0] || ({}); record: (card.match.records || [])[0] || "" }
      Team { id: away; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; team: card.teams[1] || ({}); record: (card.match.records || [])[1] || "" }
      // (Between its team's crest and the middle, nearer the middle.)
      Score { x: home.x + home.width + (middle.x - home.x - home.width) * 0.6 - width / 2; text: card.scores[0] || "" }
      Score { x: middle.x + middle.width + (away.x - middle.x - middle.width) * 0.4 - width / 2; text: card.scores[1] || "" }
      Column {
        id: middle
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -8
        spacing: 3
        Repeater {
          model: card.match.lines || []
          delegate: Text {
            required property string modelData
            required property int index
            anchors.horizontalCenter: parent.horizontalCenter
            text: modelData
            color: index === 0 ? card.theme.text : card.theme.secondary
            font.family: card.theme.textFontFamily
            font.pixelSize: index === 0 ? card.theme.size.body : card.theme.size.callout
            font.weight: index === 0 ? Font.DemiBold : Font.Normal
          }
        }
      }
    }
    // The goals, each team's under it.
    Item {
      visible: card.goals.length > 0
      width: parent.width
      height: Math.max(homeGoals.implicitHeight, awayGoals.implicitHeight)
      Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 1; height: parent.height; color: card.theme.fill("strong") }
      component Goals: Column {
        property var lines: []
        property bool towardMiddle: false
        width: parent.width / 2 - 16
        spacing: 4
        Repeater {
          model: parent.lines
          delegate: Text {
            required property string modelData
            width: parent.width
            horizontalAlignment: parent.towardMiddle ? Text.AlignRight : Text.AlignLeft
            text: modelData
            color: card.theme.secondary
            font.family: card.theme.textFontFamily
            font.pixelSize: card.theme.size.callout
          }
        }
      }
      Goals { id: homeGoals; anchors.left: parent.left; lines: card.goals[0] || []; towardMiddle: true }
      Goals { id: awayGoals; anchors.right: parent.right; lines: card.goals[1] || [] }
    }
  }
}
