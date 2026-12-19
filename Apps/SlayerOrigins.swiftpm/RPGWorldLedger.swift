import Foundation

struct RPGIndependentJob: Codable {
    var actor:String
    var title:String
    var start:Int
    var due:Int
    var consent:Int
    var result:Int
    var status:String
}
struct RPGWorldEvent: Codable {
    var check:Int
    var minute:Int
    var zone:String
    var category:String
    var value:Int
}
struct RPGWitnessMemory: Codable {
    var actor:String
    var minute:Int
    var text:String
}
enum RPGWorldLedger {
    static func advance(_ s:inout RPGState,pending:RPGPending) {
        var jobs=(s.jobs ?? [])+(pending.jobs ?? [])
        for i in jobs.indices where jobs[i].status=="ACTIVE" && jobs[i].due<=s.minute {
            jobs[i].status=jobs[i].result>=55 ? "DONE":"FAILED"
            s.note("OPERATION","Bağımsız görev · "+jobs[i].actor+" · "+jobs[i].title+" · "+jobs[i].status)
        }
        s.jobs=jobs
        var events=s.worldEvents ?? []
        for die in pending.dice where die.threshold==nil {
            events.append(RPGWorldEvent(check:die.id,minute:die.minute,zone:s.location,category:RPGEngine.category(die.value),value:die.value))
        }
        s.worldEvents=events
    }
}
