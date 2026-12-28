import QtQuick 2.15
import calamares.slideshow 1.0

Presentation {
    id: presentation

    Rectangle {
        anchors.fill: parent
        color: "#FFF3E4"
        z: -1
    }

    function onActivate() { presentation.currentSlide = 0 }

    Timer {
        interval: 12000
        running: presentation.activatedInCalamares
        repeat: true
        onTriggered: presentation.goToNextSlide()
    }

    component Message: Slide {
        id: message
        property string heading
        property string body

        Column {
            anchors.centerIn: parent
            width: parent.width * 0.8
            spacing: 16

            Image {
                anchors.horizontalCenter: parent.horizontalCenter
                source: "logo.png"
                width: 160
                height: 160
                fillMode: Image.PreserveAspectFit
            }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                font.pixelSize: 26
                font.bold: true
                color: "#4A2511"
                text: message.heading
            }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                font.pixelSize: 16
                color: "#4A2511"
                text: message.body
            }
        }
    }

    Message {
        heading: "Instalando o Caramelo OS"
        body: "Você pode deixar o computador trabalhando. Avisaremos quando terminar."
    }
    Message {
        heading: "Programas pela loja"
        body: "Milhares de programas do Flathub estão disponíveis na loja do sistema."
    }
    Message {
        heading: "Firefox já incluído"
        body: "O navegador vem direto da Mozilla e se atualiza junto com o sistema."
    }
}
