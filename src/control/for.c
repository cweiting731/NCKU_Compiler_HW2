//
// Created by WavJaby on 2026/03/26.
//

#include "for.h"

#include <WJCL/string/wjcl_string.h>

#include "lib/code_gen.h"
#include "compiler_util.h"

bool code_forLoop(Object* src) {
    if (src->type == OBJECT_TYPE_UNDEFINED)
        goto FAILED;

    compilerLog("> (for loop, count: %s)\n", object_print(src));

    // TODO: 實作 for 迴圈 IR 生成
    //   1. 推入新 scope，取得計數運算元字串（需升級到 I32）
    //   2. 依 src->type 設定 scope->u.forLoop.symbol（記錄計數器型別）
    //   3. 輸出 entry → header → phi → icmp → 條件跳轉 → body label 的完整 IR 序列
    //   完整 block 結構與各 label 命名規則見 LLVM_IR_CHEATSHEET.md §phi 節點（for 迴圈）

    LoopInfo loopInfo = {.symbol = {.type = OBJECT_TYPE_I32}};
    ScopeData* scope = scope_push_typed(SCOPE_FOR_LOOP, &loopInfo);

    buffPrintln(&ctx->code, "");
    buffPrintln(&ctx->code, "br label %%loop%d.entry", scope->id);
    buffPrintlnS(&ctx->code, "loop%d.entry:", scope->id);

    char countName[MAX_NAME_LENGTH];
    Object regCount = object_loadRegAndPromote(src, OBJECT_TYPE_I32, countName, MAX_NAME_LENGTH);
    if (regCount.type == OBJECT_TYPE_UNDEFINED) goto FAILED;
    if (src->type == OBJECT_TYPE_SYMBOL) object_free(&regCount);

    buffPrintln(&ctx->code, "br label %%loop%d.header", scope->id);
    buffPrintlnS(&ctx->code, "loop%d.header:", scope->id);
    buffPrintln(&ctx->code,
                "%%loop%d.i = phi i32 [ 0, %%loop%d.entry ], [ %%loop%d.i.next, %%loop%d.update ]",
                scope->id, scope->id, scope->id, scope->id);
    buffPrintln(&ctx->code, "%%loop%d.cond = icmp slt i32 %%loop%d.i, %s",
                scope->id, scope->id, countName);
    buffPrintln(&ctx->code, "br i1 %%loop%d.cond, label %%loop%d.body, label %%loop%d.exit",
                scope->id, scope->id, scope->id);
    buffPrintlnS(&ctx->code, "loop%d.body:", scope->id);
    ctx->blockTerminated = false;

    object_free(src);
    return false;

FAILED:
    object_free(src);
    return true;
}

bool code_forLoopEnd(Object* obj) {
    // TODO: 輸出迴圈 update/exit IR，彈出 scope
    //   輸出 update label → 計數器遞增 → 跳回 header → exit label
    //   IR 指令與 label 命名規則見 LLVM_IR_CHEATSHEET.md §phi 節點（for 迴圈）
    const ScopeData* scope = scope_peek();
    if (!ctx->blockTerminated)
        buffPrintln(&ctx->code, "br label %%loop%d.update", scope->id);
    buffPrintlnS(&ctx->code, "loop%d.update:", scope->id);
    buffPrintln(&ctx->code, "%%loop%d.i.next = add nsw i32 %%loop%d.i, 1", scope->id, scope->id);
    buffPrintln(&ctx->code, "br label %%loop%d.header", scope->id);
    buffPrintlnS(&ctx->code, "loop%d.exit:", scope->id);
    buffPrintln(&ctx->code, "");
    ctx->blockTerminated = false;
    scope_dump();
    compilerLog("< (for loop end)\n");
    return false;
}
