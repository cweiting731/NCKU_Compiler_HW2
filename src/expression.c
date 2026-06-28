#include "expression.h"

#include "lib/code_gen.h"
#include "compiler_util.h"
#include "object.h"
#include "scope.h"

static inline bool object_sameRegister(const Object* a, const Object* b) {
    return a->type == OBJECT_TYPE_REGISTER && b->type == OBJECT_TYPE_REGISTER &&
        a->value.symbol->index == b->value.symbol->index;
}

static inline bool isExpressionOperationLegal(const ExpOp eop, const ObjectType targetType) {
    if (ExpOp_isArithmetic(eop) && !ObjectType_isNumber(targetType)) {
        if (eop == OP_ADD && targetType == OBJECT_TYPE_STR) {
            // String concatenation is legal
        } else {
            yyerrorf("運算符號『%s』不適用於『%s』之屬\n", expOp2str[eop], objectType2str[targetType]);
            return false;
        }
    }
    if (ExpOp_isBooleanOnly(eop) && targetType != OBJECT_TYPE_BOOL) {
        yyerrorf("運算符號『%s』不適用於『%s』之屬\n", expOp2str[eop], objectType2str[targetType]);
        return false;
    }
    if (eop == OP_MOD && !ObjectType_isInteger(targetType)) {
        yyerrorf("運算符號『%s』不適用於『%s』之屬\n", expOp2str[eop], objectType2str[targetType]);
        return false;
    }
    return true;
}

Object code_expression(const ExpOp eop, const bool opLeft, Object* a, Object* b,
                       const YYLTYPE* aLoc, const YYLTYPE* bLoc) {
    ObjectType aValueType = object_getValueType(a), bValueType = object_getValueType(b);

    const ObjectType targetType = object_getPromotedType(aValueType, bValueType);

    // TODO: 實作二元運算式 IR 生成，完成後回傳 OBJECT_TYPE_REGISTER Object
    //   1. 分配結果暫存器（型別視運算子是否輸出布林而定）
    //   2. 驗證運算子與型別合法（isExpressionOperationLegal）
    //   3. 取得兩側運算元字串，注意 opLeft 決定 a/b 的左右方向
    //   4. 根據型別（整數/浮點）選擇對應的 IR opcode（opIRIntNames / opIRFloatNames）
    //   5. 輸出 IR 指令；字串加法需呼叫 runtime 函式而非算術指令
    //      可用的 IR opcode 與 runtime 函式見 LLVM_IR_CHEATSHEET.md
    //   6. 清理 Object，回傳 REGISTER Object
    if (targetType == OBJECT_TYPE_UNDEFINED) {
        yyerrortf("『%s』與『%s』不可同算\n", aLoc, bLoc,
                  objectType2str[aValueType], objectType2str[bValueType]);
        goto FAILED;
    }
    if (!isExpressionOperationLegal(eop, targetType))
        goto FAILED;

    Object *leftObj = opLeft ? a : b;
    Object *rightObj = opLeft ? b : a;

    const ObjectType resultType = ExpOp_isOutputLogic(eop) ? OBJECT_TYPE_BOOL : targetType;
    SymbolData resultReg = object_createRegisterSymbol(resultType);

    char leftName[MAX_NAME_LENGTH], rightName[MAX_NAME_LENGTH];
    Object leftReg = object_loadRegAndPromote(leftObj, targetType, leftName, MAX_NAME_LENGTH);
    if (leftReg.type == OBJECT_TYPE_UNDEFINED) goto FAILED;
    Object rightReg = object_loadRegAndPromote(rightObj, targetType, rightName, MAX_NAME_LENGTH);
    if (rightReg.type == OBJECT_TYPE_UNDEFINED) goto FAILED;

    if (targetType == OBJECT_TYPE_STR && eop == OP_ADD) {
        buffPrintln(&ctx->code, "%%reg%s = call ptr @wy_rt_str_concat(ptr %s, ptr %s)",
                    resultReg.name, leftName, rightName);
    } else {
        const char* llvmTypeName = objectType2llvmType[targetType];
        const char* opType = ObjectType_isFloat(targetType) ? opIRFloatNames[eop] : opIRIntNames[eop];
        if (!opType) goto FAILED;

        if (ObjectType_isInteger(targetType) && (eop == OP_ADD || eop == OP_SUB || eop == OP_MUL)) {
            buffPrintln(&ctx->code, "%%reg%s = %s nsw %s %s, %s",
                        resultReg.name, opType, llvmTypeName, leftName, rightName);
        } else {
            buffPrintln(&ctx->code, "%%reg%s = %s %s %s, %s",
                        resultReg.name, opType, llvmTypeName, leftName, rightName);
        }
    }

    Object result = (Object){OBJECT_TYPE_REGISTER, .value.symbol = cloneStruct(SymbolData, &resultReg)};
    compilerLog("exp %s %s %s -> %s\n",
                object_print(leftObj), opDebugNames[eop], object_print(rightObj), object_print(&result));

    if (leftObj->type == OBJECT_TYPE_SYMBOL) object_free(&leftReg);
    if (rightObj->type == OBJECT_TYPE_SYMBOL) object_free(&rightReg);
    if (!object_sameRegister(a, b)) object_free(a);
    object_free(b);
    return result;

FAILED:
    if (!object_sameRegister(a, b)) object_free(a);
    object_free(b);
    return (Object){.type = OBJECT_TYPE_UNDEFINED, .value = {}};
}

Object code_expressionMod(ExpOp dop, ExpOp eop, bool op_left, Object* a, Object* b,
                          YYLTYPE* dopLoc, YYLTYPE* eopLoc) {
    if (dop != OP_DIV) {
        yyerrorf("欲問所餘，必先用除\n");
        goto FAILED;
    }
    return code_expression(eop, op_left, a, b, dopLoc, eopLoc);

FAILED:
    if (!object_sameRegister(a, b)) object_free(a);
    object_free(b);
    return (Object){.type = OBJECT_TYPE_UNDEFINED, .value = {}};
}

Object code_expressionChain(ExpOp eop, bool op_left, Object* a, Object* b,
                            YYLTYPE* aLoc, YYLTYPE* bLoc) {
    return code_expression(eop, op_left, a, b, aLoc, bLoc);
}

Object code_expressionChainMod(ExpOp dop, ExpOp eop, bool op_left, Object* a, Object* b,
                               YYLTYPE* dopLoc, YYLTYPE* eopLoc) {
    if (dop != OP_DIV) {
        yyerrorf("欲問所餘，必先用除\n");
        object_free(a);
        object_free(b);
        return (Object){.type = OBJECT_TYPE_UNDEFINED, .value = {}};
    }
    return code_expressionChain(eop, op_left, a, b, dopLoc, eopLoc);
}
