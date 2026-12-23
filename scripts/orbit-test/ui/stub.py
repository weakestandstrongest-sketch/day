import sys
s = open(sys.argv[1]).read()
head = s[:s.index("    private let queue = DispatchQueue")].replace("import llama\n", "")
tail = s[s.index("/// モデルのファイルを Hugging Face"):]
mid = '''
    func requestStop() {}
    func load(url: URL, contextLength: Int) async throws -> Loaded { throw NSError(domain: "stub", code: 1) }
    func unload() async {}
    func unload(_ done: @escaping () -> Void) { done() }
    func unloadIf(name: String) async {}
    func generate(prompt: String, options: Options, onText: @escaping (String) -> Void) async throws -> Result { throw NSError(domain: "stub", code: 1) }
}

'''
open(sys.argv[1], "w").write(head + mid + tail)
