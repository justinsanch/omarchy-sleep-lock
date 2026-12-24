import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../io.github.sirjul1337.lock-explorer/Bridge.js" as Bridge
import "../io.github.sirjul1337.lock-explorer/Designs.js" as Designs

// Loaded only while this tab is open. Use Explorer's settings facade and
// presentation component. No second lock service or authentication context.
Column {
  id: page
  spacing: Style.space(8)
  signal openExplorer()
  property var api: null
  property var unsubscribe: null
  property string draft: ""
  property bool failed: false
  Component.onCompleted: {
    api = Bridge.current()
    unsubscribe = Bridge.subscribe(function() { page.api = Bridge.current() })
  }
  Component.onDestruction: if (unsubscribe) unsubscribe()
  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }
  readonly property var designs: api ? Designs.all(api.userDesigns).filter(function(d) { return !d.untrusted }) : []
  readonly property string current: api ? api.designId : ""
  readonly property int index: designs.findIndex(function(d) { return d.id === (page.draft || page.current) })
  readonly property var choice: index >= 0 ? designs[index] : null
  readonly property bool changed: !!choice && choice.id !== current
  function step(n) {
    if (designs.length) draft = designs[(index + n + designs.length) % designs.length].id
  }
  function save(ok) { failed = !ok }
  component Caption: Text {
    textFormat: Text.PlainText
    color: Commons.Color.popups.text
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }
  component Action: Button {
    bordered: true
    foreground: Commons.Color.popups.text
  }
  component Setting: Item {
    id: row
    required property string title
    required property var values
    required property string selectedValue
    signal picked(string v)
    width: parent.width
    height: box.implicitHeight
    Caption { anchors.verticalCenter: parent.verticalCenter; text: row.title }
    Dropdown {
      id: box
      anchors.right: parent.right
      width: Style.space(172)
      height: implicitHeight
      showLabel: false
      options: row.values.map(function(v) {
        return { value: v, label: v.indexOf("%") >= 0 ? v : strings.t("style." + v) }
      })
      value: row.selectedValue
      onChanged: function(v) {
        if (v !== row.selectedValue) row.picked(v)
        value = Qt.binding(function() { return row.selectedValue })
      }
    }
  }
  Caption { visible: !page.api; text: strings.t("unavailable"); width: parent.width; wrapMode: Text.WordWrap; elide: Text.ElideNone }
  Column {
    width: parent.width
    visible: !!page.api
    spacing: page.spacing
    Rectangle {
      id: frame
      width: parent.width
      height: Math.round(width * 9 / 16)
      color: Commons.Color.background
      clip: true
      Loader {
        id: preview
        active: !!page.api && !!page.choice
        width: 1600
        height: 900
        anchors.centerIn: parent
        scale: frame.width / width
        enabled: false
        focus: false
        onActiveChanged: if (active) loadHost()
        Component.onCompleted: if (active && !source.toString()) loadHost()
        function loadHost() {
          setSource(Qt.resolvedUrl("../io.github.sirjul1337.lock-explorer/LockHost.qml"), {
            inputEnabled: false, videoPlaying: false, passwordText: "",
            designId: Qt.binding(function() { return page.choice ? page.choice.id : "classic" })
          })
        }
        onLoaded: {
          var host = item
          ;["userDesigns","backgroundPath","backgroundVersion","avatarPath","avatarVersion",
            "wallpaperBlur","wallpaperDim","uiScale","twelveHour","language","holdStill",
            "showLayoutBadge","showCapsBadge","allowPasswordToggle","showAuthIcons",
            "fullName","revision"].forEach(function(k) {
            var key = ({wallpaperBlur:"wallpaperBlurValue",wallpaperDim:"wallpaperDimShift",
              holdStill:"motionReduced",fullName:"accountName",revision:"designsRevision"})[k] || k
            var initial = host[k]
            host[k] = Qt.binding(function() { return page.api ? page.api[key] : initial })
          })
        }
      }
      Caption { anchors.centerIn: parent; visible: preview.status === Loader.Error; text: strings.t("unavailable") }
    }
    Row {
      width: parent.width
      spacing: page.spacing
      Action { id: prev; text: "‹"; tooltipText: strings.t("previous"); onClicked: page.step(-1) }
      Dropdown {
        id: picker
        width: parent.width - prev.width - next.width - parent.spacing * 2
        anchors.verticalCenter: parent.verticalCenter
        showLabel: false
        options: page.designs.map(function(d) { return {value:d.id, label:String(d.name).replace(/</g,"‹").slice(0,80)} })
        value: page.choice ? page.choice.id : ""
        onChanged: function(v) {
          page.draft = v
          value = Qt.binding(function() { return page.choice ? page.choice.id : "" })
        }
      }
      Action { id: next; text: "›"; tooltipText: strings.t("next"); onClicked: page.step(1) }
    }
    Row {
      width: parent.width
      spacing: page.spacing
      Action {
        width: (parent.width - parent.spacing) / 2
        text: strings.t(page.changed ? "applyDesign" : "activeDesign")
        enabled: page.changed
        selected: page.changed
        onClicked: {
          page.save(page.api.setDesign(page.choice.id, undefined, false))
          if (!page.failed) page.draft = ""
        }
      }
      Action { width: (parent.width - parent.spacing) / 2; text: strings.t("fullExplorer"); onClicked: page.openExplorer() }
    }
    Setting {
      title: strings.t("blur"); values: ["design","sharp","soft","heavy"]
      selectedValue: page.api ? page.api.wallpaperBlur : "design"
      onPicked: v => page.save(page.api.setWallpaperBlur(v))
    }
    Setting {
      title: strings.t("dim"); values: ["design","lighter","darker"]
      selectedValue: page.api ? page.api.wallpaperDim : "design"
      onPicked: v => page.save(page.api.setWallpaperDim(v))
    }
    Setting {
      title: strings.t("size"); values: ["100%","125%","150%"]
      selectedValue: Math.round((page.api ? page.api.uiScale : 1)*100) + "%"
      onPicked: v => page.save(page.api.setUiScale(v))
    }
    Setting {
      title: strings.t("motion"); values: ["off","on","battery"]
      selectedValue: page.api ? page.api.reduceMotion : "off"
      onPicked: v => page.save(page.api.setReduceMotion(v))
    }
    Setting {
      title: strings.t("unlock"); values: ["fade","zoom","rise","none"]
      selectedValue: page.api ? page.api.unlockAnimation : "none"
      onPicked: v => page.save(page.api.setUnlockAnimation(v))
    }
    Caption { width: parent.width; text: strings.t(page.failed ? "failed" : "instant"); font.pixelSize: Style.font.caption; wrapMode: Text.WordWrap }
  }
}
