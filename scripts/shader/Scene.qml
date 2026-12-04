//@ pragma Env QS_NO_RELOAD_POPUP=1
import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Ui
import "plugins/vgs.voice" as Voice
import "plugins/vgs.voice/Appearance.js" as VoiceLook
import "plugins/vgs.jarvis" as Jarvis
import "plugins/vgs.jarvis/Appearance.js" as JarvisLook
import "plugins/vgs.launcher/Appearance.js" as LauncherLook
import "plugins/vgs.notifications/Appearance.js" as NotificationLook

// One layer, no shell or plugin services, drawing the shader
// VGS_SHADER_NAME names: VoiceOrb, Voice's plasma orb fed a steady level
// as the bridge's frames would feed it, or Jarvis's orb speaking at
// playback level 1 at its shipped canvas, in the style and look the
// runner hands it as VGS_ORB_STYLE and VGS_ORB_REDUCED: one scene per
// option of the manifest's Orb style setting (jarvis-orb-<value>), and the
// reduced look of the setting's default style, which nothing selects yet
// (jarvis-orb-reduced). scripts/measure-shader.sh reads the list and sets
// both. Speaking is the one look
// whose level widens the orb's radius (Appearance.js `driveRadius`), and
// each style's shader returns at once past its reach, so it draws the
// largest area: the stress case. A style's other exits depend on its
// state, so a scene bounds no other state's cost. radial-backdrop draws
// qs.Ui's RadialBackdrop by itself with Voice's disc settings and canvas.
// jarvis-orb-motion-<style>
// is the same orb as the overlay moves it, in a frame with room for the
// move: it opens, rising the look's `orb.rise` over `orb.move` with
// `orb.moveEasing` as Bubble.qml's `rest` does, speaks for one move's time
// and closes the same way, over and over. The closed overlay hides, so the
// next open starts at once. glass-lens draws one GlassSurface pass on a
// Jarvis-sized plate: a held request filling the room under the orb. The
// glass-lens ceiling applies only to that isolated scene.
// The separate launcher and notification-stack scenes report off/on costs
// for the shared GlassSurface with each plugin's card geometry. launcher
// is the launcher's own card at its tallest, the share of the output its
// look allows; a picker a caller sizes wider is not drawn.
// notification-stack is as many toasts at their tallest as fill the
// stack's room on this output, each with its edge light running, as a
// stack draws them while the inbox is closed. The pass grows with the
// cards' area, so the largest card and the fullest stack bound the others.
// The off scene keeps the same
// animation and background; only the shader stops drawing, in each of
// the scene's effects that draws it. In launcher and notification-stack
// the off scene hides each GlassSurface, so the reading covers the whole
// glass. These two scenes have no costly scene. The scene selects the
// shader's own effect by its pack, so a visual with a second effect still
// measures its own.
ShellRoot {
    id: root
    property int frames: 0
    property real previous: 0
    property var presentation: []
    readonly property string mode: Quickshell.env("VGS_SHADER_MODE")
    readonly property string shader: Quickshell.env("VGS_SHADER_NAME")
    readonly property bool complete: frames >= 730

    readonly property var packs: ({ voiceorb: "voiceorb.frag.qsb", plasma: "plasma.frag.qsb",
                                    "radial-backdrop": "radialbackdrop.frag.qsb", "glass-lens": "glasslens.frag.qsb" })
    // The orb style and look a jarvis-orb scene draws, as the runner hands
    // them: empty and "0" for any other scene.
    readonly property string orbStyle: Quickshell.env("VGS_ORB_STYLE")
    readonly property bool orbReduced: Quickshell.env("VGS_ORB_REDUCED") === "1"
    readonly property string pack: orbStyle === "" ? packs[shader] || "" : orbStyle + ".frag.qsb"
    readonly property bool motion: shader.startsWith("jarvis-orb-motion-")

    function plant(scene) {
        if (root.pack === "") return;
        // A moving orb's effects are its orb's, inside the frame that moves it.
        const item = scene.moved || scene;
        // A GlassSurface builds its lens pass in a Loader.
        const effects = item.children.map(child => child instanceof Loader ? child.item : child).filter(child => child instanceof ShaderEffect);
        const drawn = effects.filter(child => String(child.fragmentShader).endsWith("/" + root.pack));
        drawn.forEach(effect => {
            if (root.mode === "off") effect.visible = false;
            if (root.mode === "costly") effect.fragmentShader = Qt.resolvedUrl("costly-" + root.shader + ".frag.qsb");
        });
    }

    PanelWindow {
        id: layer
        screen: Quickshell.screens[0]
        implicitWidth: visual.implicitWidth
        implicitHeight: visual.implicitHeight
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "vgs:shader-measure"
        // Both scenes submit a draw, including the off baseline.
        Rectangle { anchors.fill: parent; color: Theme.color.background }
        Loader {
            id: visual
            anchors.fill: parent
            sourceComponent: root.shader === "plasma" ? plasma : root.shader === "radial-backdrop" ? radialBackdrop
                : root.orbStyle !== "" ? (root.motion ? moving : particle) : root.shader === "glass-lens" ? plate
                : root.shader === "launcher" ? launcherCard : root.shader === "notification-stack" ? toastStack : orb
            onLoaded: root.plant(item)
        }
        // QQuickWindow.update requests rendering even without scene changes:
        // https://doc.qt.io/qt-6/qquickwindow.html#update
        // Keep the same frame requests in every scene, including the hidden shader.
        FrameAnimation {
            running: !root.complete && visual.Window.window !== null
            onTriggered: visual.Window.window.update()
        }
        Connections {
            target: visual.Window.window
            function onFrameSwapped() {
                const now = Date.now();
                if (root.previous > 0 && !root.complete)
                    root.presentation.push(now - root.previous);
                root.previous = now;
                root.frames++;
            }
        }
    }
    Component {
        id: orb
        VoiceOrb {
            active: !root.complete
            level: 0.8
            secondaryLevel: 0.5
        }
    }
    Component {
        id: plasma
        Voice.Plasma {
            id: drawn
            active: !root.complete
            Timer {
                interval: 20
                repeat: true
                running: drawn.active
                onTriggered: drawn.push(0.8)
            }
        }
    }
    Component {
        id: radialBackdrop
        Item {
            id: canvas
            readonly property var look: Theme.appearance(VoiceLook.TOKENS, VoiceLook.LIGHT)
            implicitWidth: look.plasma.size
            implicitHeight: look.plasma.size

            RadialBackdrop {
                anchors.fill: parent
                readonly property var discLook: canvas.look.backdrop
                readonly property real diameter: 2 * discLook.corner
                boxes: [{ x: (width - diameter) / 2, y: (height - diameter) / 2, w: diameter, h: diameter,
                          corner: discLook.corner, peak: discLook.peak, fade: discLook.fade, inset: 0, ink: discLook.ink }]
                join: 1
                blend: 1
                falloff: discLook.falloff
                halo: null
            }
        }
    }
    Component {
        id: particle
        Jarvis.ParticleOrb {
            active: !root.complete
            look: Theme.appearance(JarvisLook.TOKENS, JarvisLook.LIGHT)
            phase: "speaking"
            playback: 1
            style: root.orbStyle
            reduced: root.orbReduced
        }
    }
    Component {
        id: moving
        Item {
            id: frame
            readonly property var look: Theme.appearance(JarvisLook.TOKENS, JarvisLook.LIGHT)
            readonly property Item moved: orb
            // 1 at rest, 0 the look's rise under it, as Bubble.qml's `rest`.
            property real rest: 0
            implicitWidth: orb.implicitWidth
            implicitHeight: orb.implicitHeight + look.orb.rise
            Jarvis.ParticleOrb {
                id: orb
                y: (1 - frame.rest) * frame.look.orb.rise
                active: !root.complete
                look: frame.look
                phase: "speaking"
                playback: 1
                style: root.orbStyle
                reduced: root.orbReduced
            }
            SequentialAnimation on rest {
                running: !root.complete
                loops: Animation.Infinite
                NumberAnimation { from: 0; to: 1; duration: frame.look.orb.move; easing.type: frame.look.orb.moveEasing }
                PauseAnimation { duration: frame.look.orb.move }
                NumberAnimation { from: 1; to: 0; duration: frame.look.orb.move; easing.type: frame.look.orb.moveEasing }
            }
        }
    }
    Component {
        id: plate
        GlassSurface {
            readonly property var plateLook: Theme.appearance(JarvisLook.TOKENS, JarvisLook.LIGHT, { surface: "jarvis", clear: JarvisLook.CLEAR })
            // The request card's width, and the output's height less the
            // overlay's two margins, what the orb draws and the plates' gap.
            // The output is read from Quickshell: inside an Item `layer`
            // names the item's own layer, not the window above. A
            // ShellScreen's height is the screen's
            // (https://quickshell.org/docs/v0.3.1/types/Quickshell/ShellScreen/).
            implicitWidth: plateLook.layout.prompt + 2 * plateLook.plate.card.paddingX
            implicitHeight: Quickshell.screens[0].height - plateLook.layout.margin - plateLook.layout.bottom
                - Math.round(plateLook.orb.reach * plateLook.orb.size) - plateLook.plate.gap
            surface: "jarvis"
            standard: ({ background: plateLook.plate.card.base, border: plateLook.plate.card.border, radius: plateLook.plate.card.radius })
        }
    }
    Component {
        id: launcherCard
        Item {
            id: launcher
            readonly property var look: Theme.appearance(LauncherLook.TOKENS, LauncherLook.LIGHT, { surface: "launcher", clear: LauncherLook.CLEAR })
            implicitWidth: card.width
            implicitHeight: card.height
            // Launcher.qml's card at rest: the look's width, and the
            // tallest share of the output its rows may fill.
            GlassSurface {
                id: card
                visible: root.mode !== "off"
                width: launcher.look.card.width
                height: Math.round(Quickshell.screens[0].height * launcher.look.card.tallest)
                radius: Math.min(card.height / 2, launcher.look.card.radius)
                surface: "launcher"
                padding: launcher.look.card.padding
            }
        }
    }
    Component {
        id: toastStack
        Item {
            id: stack
            readonly property var look: Theme.appearance(NotificationLook.TOKENS, NotificationLook.LIGHT, { surface: "notifications", clear: NotificationLook.CLEAR })
            // Stack.qml's top stack: the first card a slot's gap below the
            // stack's edge gap, each next one a card and a gap below it,
            // and as many whole cards as end above the far gap. Each card
            // is CardFace's glass under a settled toast at the look's
            // tallest card.
            readonly property real pitch: look.card.maxHeight + look.card.gap
            readonly property int cards: Math.floor((implicitHeight - look.stack.edge - look.stack.far) / pitch)
            // Keep the scroll frame's width and side room (CardScroll.qml).
            implicitWidth: look.card.width + 2 * look.stack.pad
            implicitHeight: Quickshell.screens[0].height
            Repeater {
                model: stack.cards
                GlassSurface {
                    required property int index
                    visible: root.mode !== "off"
                    x: stack.look.stack.pad
                    y: stack.look.stack.edge + stack.look.card.gap + index * stack.pitch
                    width: stack.look.card.width
                    height: stack.look.card.maxHeight
                    radius: stack.look.radius.card
                    surface: "notifications"
                }
            }
        }
    }
    IpcHandler {
        target: "shader"
        function result(): string {
            return JSON.stringify({
                complete: root.complete, frames: root.frames,
                window: String(visual.Window.window),
                scale: visual.Window.window === null ? 0 : visual.Window.window.devicePixelRatio,
                presentation: root.presentation
            });
        }
    }
}
