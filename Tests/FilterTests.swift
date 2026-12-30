import Foundation

extension Discovery {
    static func filters(_ rows: [Service]) {
        let nodes = Scope.personal.filter(rows, query:"node")
        expect(nodes.allSatisfy({ $0.kind == .personal }) && rows.filter { $0.kind == .personal && $0.binary == "node" }.allSatisfy { item in
            nodes.contains { $0.id == item.id }
        }, "同名 node 可以按来源筛选")
        expect(Scope.review.filter(rows).allSatisfy { $0.reclaimable || $0.guide.optional }, "风险筛选不会混入系统组件")
        expect(Scope.timed.filter(rows).allSatisfy { $0.job?.timed == true }, "定时任务与常驻服务分组")
        for row in rows where row.managed != nil {
            expect(row.operations.allSatisfy { $0 == .finishRun || $0 == .extendRun }, "登记任务不提供直接终止进程操作")
        }
        for row in rows where row.kind != .personal && !row.reclaimable && row.managed == nil {
            if !row.operations.isEmpty { expect(false, "只开放用户服务和明确的临时进程") }
        }
        expect(!Scope.apple.filter(rows).isEmpty && Scope.apple.filter(rows).allSatisfy { $0.operations.isEmpty }, "系统组件只读")
    }
}
