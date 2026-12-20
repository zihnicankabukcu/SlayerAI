import Foundation

@main struct ArtifactFixtures {
    static func main() {
        precondition(ArtifactCore.validName("rapor.pdf"))
        precondition(ArtifactCore.validName("Türkçe-v2.csv"))
        for bad in ["", "../foo.txt", ".hidden.txt", "a/b.txt", "a\\b.txt", "a\n.txt", " name.txt", "noextension"] {
            precondition(!ArtifactCore.validName(bad))
        }
        let source = Data("a,b\r\n1,2".utf8)
        precondition(ArtifactCore.revision(source, content: "\r\n3,4", append: true) == Data("a,b\r\n1,2\r\n3,4".utf8))
        precondition(ArtifactCore.revision(source, content: "yeni", append: false) == Data("yeni".utf8))
        precondition(ArtifactCore.revision(Data([0xff]), content: "x", append: true) == nil)
        precondition(ArtifactCore.revision(Data(repeating: 65, count: ArtifactCore.limit), content: "x", append: true) == nil)
        precondition(source == Data("a,b\r\n1,2".utf8))
        print("Artifact fixtures passed")
    }
}
