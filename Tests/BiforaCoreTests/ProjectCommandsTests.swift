import Foundation
import Testing
@testable import BiforaCore

@Suite struct ProjectCommandsTests {
    @Test func readsScriptsInTheirOrder() {
        let json = #"""
        {
          "name": "web", "version": "1.0.0",
          "config": { "zeta": "z" },
          "scripts": {
            "dev": "vite",
            "build": "tsc && vite build",
            "test:unit": "vitest run --reporter \"dot\"",
            "lint": "eslint ."
          },
          "devDependencies": { "vite": "5" }
        }
        """#
        let scripts = ProjectCommands.orderedObject("scripts", in: json)
        #expect(scripts.map(\.0) == ["dev", "build", "test:unit", "lint"])
        #expect(scripts[2].1 == #"vitest run --reporter "dot""#)
        #expect(ProjectCommands.orderedObject("scripts", in: #"{"name":"x"}"#).isEmpty)
        #expect(ProjectCommands.orderedObject("scripts", in: "not json").isEmpty)
    }

    @Test func readsMakefileTargets() {
        let makefile = """
        CC := clang
        PREFIX ?= /usr/local
        .PHONY: all test clean

        all: build ## Build everything
        build: main.o
        \tcc -o app main.o
        %.o: %.c
        \tcc -c $<
        test install:: build
        debug: CFLAGS = -g
        # a comment: not a target
        clean:
        \trm -f app
        build: more
        """
        let targets = ProjectCommands.makeTargets(makefile)
        #expect(targets.map(\.0) == ["all", "build", "test", "install", "clean"])
        #expect(targets[0].1 == "Build everything")
        #expect(targets[1].1 == nil)
    }

    @Test func readsJustRecipes() {
        let justfile = """
        set shell := ["zsh", "-c"]
        version := "1.0"
        alias b := build

        # Build the app
        build:
            swift build

        # Needs a target
        deploy target:
            ./deploy {{target}}

        serve port="8080":
            python -m http.server {{port}}

        _helper:
            echo hidden

        [private]
        secret:
            echo hidden

        @test *args:
            swift test {{args}}
        """
        let recipes = ProjectCommands.justRecipes(justfile)
        #expect(recipes.map(\.0) == ["build", "serve", "test"])
        #expect(recipes[0].1 == "Build the app")
        #expect(recipes[1].1 == nil)
    }

    @Test func findsTheCommandsOfAFolderAndOfThoseAbove() throws {
        let box = try Sandbox()
        try box.file("repo/Makefile", "check:\n\techo ok\n")
        try box.file("repo/pnpm-lock.yaml", "")
        try box.file("repo/web/package.json", #"{"scripts":{"dev":"vite","build":"vite build"}}"#)
        try box.file("repo/web/src/main.ts", "")
        try box.file("repo/tool/Package.swift", """
            let package = Package(name: "Tool", targets: [
                .executableTarget(name: "tool"), .executableTarget(name: "helper"), .testTarget(name: "ToolTests"),
            ])
            """)
        try box.file("repo/cli/Cargo.toml", "")
        try box.file("repo/svc/go.mod", "module x")
        try box.file("repo/svc/main.go", "package main")
        try box.file("repo/app/App.csproj", "")
        try box.file("repo/two/A.csproj", "")
        try box.file("repo/two/All.sln", "")
        let root = box.url("repo")

        // From a folder inside the package: its scripts, then the Makefile above.
        let fromSource = ProjectCommands.groups(for: box.url("repo/web/src"), root: root)
        #expect(fromSource.map(\.source) == ["package.json", "Makefile"])
        #expect(fromSource[0].tool == "pnpm")
        #expect(fromSource[0].commands.map(\.command) == ["pnpm run dev", "pnpm run build"])
        #expect(fromSource[0].commands[0].directory.lastPathComponent == "web")
        #expect(fromSource[0].commands[0].detail == "vite")
        #expect(fromSource[1].commands.map(\.command) == ["make check"])
        // Without a repository only the folder itself counts.
        #expect(ProjectCommands.groups(for: box.url("repo/web/src"), root: nil).isEmpty)

        let swift = ProjectCommands.groups(in: box.url("repo/tool"))
        #expect(swift.first?.commands.map(\.command) == ["swift build", "swift test", "swift build -c release", "swift run tool", "swift run helper"])
        #expect(ProjectCommands.groups(in: box.url("repo/cli")).first?.commands.map(\.command) == ["cargo build", "cargo check", "cargo test", "cargo run"])
        #expect(ProjectCommands.groups(in: box.url("repo/svc")).first?.commands.last?.command == "go run .")
        #expect(ProjectCommands.groups(in: box.url("repo/app")).first?.commands.map(\.command) == ["dotnet build", "dotnet test", "dotnet run"])
        let two = try #require(ProjectCommands.groups(in: box.url("repo/two")).first)
        #expect(two.commands.map(\.command) == [
            "dotnet build All.sln", "dotnet test All.sln", "dotnet build A.csproj", "dotnet test A.csproj", "dotnet run --project A.csproj",
        ])
    }

    @Test func choosesThePackageManager() throws {
        let box = try Sandbox()
        try box.file("a/package.json", #"{"packageManager":"yarn@4.1.0"}"#)
        try box.file("b/package.json", "{}")
        try box.file("b/bun.lock", "")
        try box.file("c/package.json", "{}")
        func manager(_ folder: String) -> String {
            ProjectCommands.packageManager(json: (try? String(contentsOf: box.url(folder + "/package.json"), encoding: .utf8)) ?? "",
                                           folder: box.url(folder), top: box.url(folder).path)
        }
        #expect(manager("a") == "yarn")
        #expect(manager("b") == "bun")
        #expect(manager("c") == "npm")
    }
}
