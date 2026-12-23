import Foundation
@main struct VideoFixtures {
    static func main() throws {
        let mp4 = Data([0,0,0,24]) + Data("ftypisom000000000000".utf8)
        func make(_ input: VideoCore.Input) throws -> URLRequest {
            try VideoCore.request(prompt:"test",source:input,seconds:5,resolution:"720p",aspect:"9:16",key:"test-only")
        }
        for input in [VideoCore.Input.text,.image(Data([255,216,255,1])),.edit(mp4)] {
            let r = try make(input)
            precondition(r.url?.host == "generativelanguage.googleapis.com" && r.httpMethod == "POST")
            let body = try JSONSerialization.jsonObject(with:r.httpBody!) as! [String:Any]
            precondition(body["store"] as? Bool == false && body["input"] != nil)
            let format = body["response_format"] as! [String:String]
            if case .edit = input { precondition(format.count == 1) } else { precondition(format["duration"] == "5s") }
        }
        precondition((try? make(.edit(Data()))) == nil)
        func reply(_ type:String, _ state:String = "completed") throws -> Data {
            let content = [["type":"video","mime_type":"video/mp4","data":mp4.base64EncodedString()]]
            let step: [String:Any] = ["type":type,"content":content]
            return try JSONSerialization.data(withJSONObject:["steps":[step],"status":state] as [String:Any])
        }
        let clip = try VideoCore.decode(reply("model_output"),status:200)
        precondition(clip == mp4)
        precondition((try? VideoCore.decode(reply("user_input"),status:200)) == nil)
        precondition((try? VideoCore.decode(reply("model_output","failed"),status:200)) == nil)
        precondition((try? VideoCore.decode(reply("model_output"),status:429)) == nil)
        print("Video fixtures passed")
    }
}
