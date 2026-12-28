import Foundation
import Testing
@testable import BiforaCore

@Suite struct KubernetesTests {
    @Test func keepsTheAddressOfAPod() throws {
        let pod = KubePod(namespace: "shop", name: "web-7d9f", phase: "Running", containers: ["app", "sidecar"])
        var location = pod.location(context: "arn:aws:eks:eu-west-1:123:cluster/prod", container: "app")
        location.path = "/srv/a b"
        let url = location.url
        #expect(url.scheme == "k8s" && url.host == "web-7d9f")
        let back = try #require(RemoteLocation(url: url))
        #expect(back == location)
        #expect(back.kube?.context == "arn:aws:eks:eu-west-1:123:cluster/prod")
        #expect(back.isKubernetes && back.isContainer)
        #expect(back.title == "shop/web-7d9f › app")
        #expect(back.displayAddress == "k8s://arn:aws:eks:eu-west-1:123:cluster/prod/shop/web-7d9f/app:/srv/a b")
        // Children, parents and the server keep the pod.
        #expect(back.child("x.txt").kube == back.kube && back.parent?.kube == back.kube)
        #expect(back.server.kube == back.kube && back.server.path.isEmpty)
        // No folder: the working folder of the container.
        #expect(RemoteLocation(url: pod.location(context: "kind").url)?.path == "")
        #expect(RemoteLocation.isAddress("k8s://web?namespace=shop"))
        // Docker and SFTP addresses are as they were.
        #expect(RemoteLocation(url: URL(string: "docker://db/var")!)?.kube == nil)
        #expect(RemoteLocation(url: URL(string: "sftp://me@h")!)?.path == "")
    }

    @Test func readsWhatKubectlPrints() {
        let output = """
        shop       web-7d9f     Running   app,sidecar
        default    job-1        Succeeded  run
        kube-system coredns-1   Running   coredns
        default    empty        Pending   <none>
        """
        let pods = KubeListing.pods(output)
        #expect(pods.map(\.name) == ["empty", "job-1", "coredns-1", "web-7d9f"])
        #expect(pods.last?.containers == ["app", "sidecar"] && pods.last?.isRunning == true)
        #expect(pods.first?.containers.isEmpty == true && pods[1].isRunning == false)
        #expect(KubeListing.names("kind-dev\n  prod-eu \n\n") == ["kind-dev", "prod-eu"])
    }

    @Test func knowsTheContextsOfProduction() {
        #expect(KubeListing.matches("gke_shop_eu_PROD", patterns: "*prod*"))
        #expect(KubeListing.matches("live-eu", patterns: "*prod*; live-*"))
        #expect(!KubeListing.matches("kind-dev", patterns: "*prod*; live-*"))
        #expect(!KubeListing.matches("prod", patterns: ""))
        #expect(KubeListing.matches("staging-1", patterns: "staging-?"))
    }

    @Test func runsKubectlInTheContainer() {
        var location = KubePod(namespace: "shop", name: "web", phase: "Running", containers: ["app"])
            .location(context: "prod", container: "app")
        location.path = "/srv"
        let connection = KubernetesConnection(pod: location, tool: URL(fileURLWithPath: "/opt/homebrew/bin/kubectl"))
        #expect(connection.execArguments(["ls"]) == ["--context", "prod", "-n", "shop", "exec", "web", "-c", "app", "--", "ls"])
        #expect(connection.execArguments(["cat"], input: true).contains("-i"))
        let terminal = connection.terminalLaunch(folder: "/srv/it's", command: "")
        #expect(terminal.arguments.prefix(7) == ["--context", "prod", "-n", "shop", "exec", "-i", "-t"])
        #expect(terminal.arguments.last?.hasPrefix(#"cd '/srv/it'\''s' 2>/dev/null; if command -v bash"#) == true)
        #expect(connection.scriptLaunch()?.arguments.suffix(3) == ["--", "sh", "-s"])
        // The current context and the pod's own container: none named.
        let plain = KubernetesConnection(pod: KubePod(namespace: "", name: "p", phase: "Running", containers: []).location(context: ""),
                                         tool: nil)
        #expect(plain.execArguments(["pwd"]) == ["exec", "p", "--", "pwd"])
        #expect(plain.acceptsCommands == false && plain.scriptLaunch() == nil)
    }
}

/// On a real cluster, when `BIFORA_TEST_KUBECONFIG` names its config and
/// it has a running pod `shop/web` with a container `app` (see TESTING.md).
@Suite struct KubernetesClusterTests {
    @Test func browsesAndChangesAPod() throws {
        guard let config = ProcessInfo.processInfo.environment["BIFORA_TEST_KUBECONFIG"] else { return }
        let tool = try #require(KubeTool.find(path: "/opt/homebrew/bin:/usr/local/bin"))
        let environment = ["KUBECONFIG": config]
        let contexts = try KubernetesConnection.contexts(tool: tool, environment: environment)
        let context = try #require(contexts.current)
        let pod = try #require(KubernetesConnection.pods(context: context, tool: tool, environment: environment).first { $0.name == "web" })
        #expect(pod.containers.contains("app"))

        let connection = KubernetesConnection(pod: pod.location(context: context, container: "app"), tool: tool)
        connection.environment = environment
        try connection.connect()
        let names = Set(try connection.list("/srv").map(\.name))
        #expect(names.isSuperset(of: ["a file [1].txt", "sub dir"]))
        #expect(Set(try connection.tree("/srv").map(\.relative)).isSuperset(of: ["a file [1].txt", "sub dir", "sub dir/b.txt"]))

        let box = try Sandbox()
        try box.dir("local")
        try connection.download(["/srv/a file [1].txt", "/srv/sub dir"], to: box.url("local"))
        #expect(box.read("local/a file [1].txt") == "hello\n")
        #expect(box.read("local/sub dir/b.txt") == "deep\n")

        try box.file("up/it's.sh", "#!/bin/sh\n")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: box.url("up/it's.sh").path)
        try connection.makeDirectory("/srv/made")
        #expect(throws: SFTPError.failed(L("«%@» esiste già.", "made"))) { try connection.makeDirectory("/srv/made") }
        try connection.perform(SFTPTransfer.uploadSteps([box.url("up")], into: "/srv/made")) { _, _ in }
        let uploaded = try connection.list("/srv/made/up").first { $0.name == "it's.sh" }
        #expect(uploaded?.permissions == "rwxr-xr-x" && uploaded?.size == 10)

        try connection.rename([("/srv/made/up/it's.sh", "/srv/made/up/run.sh")])
        #expect(throws: SFTPError.self) { try connection.rename([("/srv/made/up/run.sh", "/srv/made/up")]) }
        try connection.remove([("/srv/made", true)])
        #expect(Set(try connection.list("/srv").map(\.name)) == names)
        #expect(throws: SFTPError.self) { try connection.list("/srv/missing") }
    }
}
