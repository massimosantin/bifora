import Foundation
import Testing
@testable import BiforaCore

@Suite struct KubernetesToolsTests {
    @Test func buildsTheCommands() throws {
        let target = KubeTarget(context: "dev", namespace: "shop", container: "app")
        #expect(KubeCommands.logs(target, pod: "web", previous: false, tail: 100)
                == ["--context", "dev", "-n", "shop", "logs", "web", "-c", "app", "-f", "--tail=100"])
        #expect(KubeCommands.logs(KubeTarget(context: "", namespace: "shop"), pod: "web", previous: true)
                == ["-n", "shop", "logs", "web", "--previous"])
        #expect(KubeCommands.portForward(target, pod: "web", local: 8080, remote: 80)
                == ["--context", "dev", "-n", "shop", "port-forward", "pod/web", "8080:80"])
        #expect(KubeCommands.helmTemplate("/src/charts/web") == ["template", "web", "/src/charts/web"])
        #expect(KubeCommands.configData(context: "dev", namespace: "shop").prefix(6) == ["--context", "dev", "-n", "shop", "get", "configmaps,secrets"])

        // A kustomization folder is -k; files are -f each.
        let box = try Sandbox()
        try box.file("overlay/kustomization.yaml", "resources: []\n")
        try box.file("chart/Chart.yaml", "name: web\n")
        let overlay = box.url("overlay").path
        #expect(KubeCommands.isKustomization(overlay) && !KubeCommands.isKustomization(box.root.path))
        #expect(KubeCommands.isChart(box.url("chart").path))
        #expect(KubeCommands.sources([overlay], isKustomization: KubeCommands.isKustomization) == ["-k", overlay])
        #expect(KubeCommands.sources(["/a.yaml", "/b.yaml"], isKustomization: { _ in false }) == ["-f", "/a.yaml", "-f", "/b.yaml"])
        #expect(KubeCommands.apply(context: "prod", sources: ["-f", "/a.yaml"]) == ["--context", "prod", "apply", "-f", "/a.yaml"])
        #expect(KubeCommands.diff(context: "", sources: ["-k", "/o"]) == ["diff", "-k", "/o"])
    }

    @Test func readsPorts() {
        #expect(KubeCommands.ports("8080:80")! == (8080, 80))
        #expect(KubeCommands.ports(" 5432 ")! == (5432, 5432))
        #expect(KubeCommands.ports("0:80") == nil)
        #expect(KubeCommands.ports("8080:") == nil)
        #expect(KubeCommands.ports("a:b") == nil)
        #expect(KubeCommands.ports("1:2:3") == nil)
    }

    @Test func readsConfigMapsAndSecrets() {
        let json = """
        {"items": [
          {"kind": "Secret", "metadata": {"name": "db", "creationTimestamp": "2026-11-30T10:00:00Z"},
           "data": {"password": "czNjcjN0"}},
          {"kind": "ConfigMap", "metadata": {"name": "web"},
           "data": {"app.conf": "port=80\\n"}, "binaryData": {"logo.bin": "AAEC"}},
          {"kind": "Pod", "metadata": {"name": "ignored"}}
        ]}
        """
        let objects = KubeConfigData.parse(Data(json.utf8))
        #expect(objects.map(\.name) == ["web", "db"])
        #expect(objects[0].kind == .configMap && objects[0].values["app.conf"] == Data("port=80\n".utf8))
        #expect(objects[0].values["logo.bin"] == Data([0, 1, 2]))
        #expect(objects[1].kind == .secret && objects[1].values["password"] == Data("s3cr3t".utf8))
        #expect(objects[1].created == ISO8601DateFormatter().date(from: "2026-11-30T10:00:00Z"))
        #expect(KubeConfigData.parse(Data("nonsense".utf8)).isEmpty)

        let location = RemoteLocation.kubernetesConfig(context: "dev", namespace: "shop")
        #expect(location.isKubernetesConfig && location.isKubernetes && location.isContainer)
        #expect(RemoteLocation(url: location.url) == location)
        #expect(location.title == "shop — ConfigMap, Secret")
        #expect(location.child("secrets").displayAddress == "k8s://dev/shop (ConfigMap, Secret):/secrets")
        let connection = KubeConfigDataConnection(location: location, tool: nil)
        #expect(connection.acceptsCommands == false)
        #expect(throws: SFTPError.self) { try connection.makeDirectory("/x") }
        #expect(throws: SFTPError.self) { try connection.remove([("/secrets/db", true)], onItem: { _ in }) }
    }
}
