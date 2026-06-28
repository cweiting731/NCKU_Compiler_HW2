/* compiler.y - 文言文編譯器語法定義 */
%code requires {
    #define YYLTYPE_IS_DECLARED 1
    #define YYLTYPE_IS_TRIVIAL 1
}

%{
    #include "compiler_util.h"
    #include "main.h"
    #include "expression.h"
    #include <string.h>
    #include "value_data.h"
    #include "scope.h"
    #include "control/if.h"
    #include "control/for.h"
    #include "control/while.h"
    #include "control/function.h"

    /* 一些暫存用的全域變數 */
    static ValueData activeValueDataStorage = {0};
    static ValueData* activeValueData = NULL;
    static Object activeArray = { .type = OBJECT_TYPE_UNDEFINED };
    static Object activeFuncObj = { .type = OBJECT_TYPE_UNDEFINED };
    static FuncCallInfo* activeFuncCall = NULL;
    static ObjectType activeParamType = OBJECT_TYPE_UNDEFINED;

    // 複製一個 Object，deep copy 內部的 value
    static Object parser_cloneObject(const Object* src)
    {
        Object dst = *src;
        switch (src->type)
        {
            case OBJECT_TYPE_STR:
                dst.value.str = src->value.str ? strdup(src->value.str) : NULL;
                break;
            case OBJECT_TYPE_I32:
            case OBJECT_TYPE_I64:
            case OBJECT_TYPE_F64:
            case OBJECT_TYPE_NUM:
                dst.value.number = src->value.number
                    ? cloneStruct(ScientificNotation, src->value.number) : NULL;
                break;
            case OBJECT_TYPE_REGISTER:
                dst.value.symbol = src->value.symbol
                    ? symbol_clone(src->value.symbol) : NULL;
                break;
            default:
                break;
        }
        return dst;
    }

    // 把結果存到 ctx->last_result
    static void parser_setLastResult(const Object* obj)
    {
        object_free(&ctx->last_result);
        ctx->last_result = parser_cloneObject(obj);
    }

    // 拿上一次的結果出來
    static Object parser_getLastResult()
    {
        if (ctx->last_result.type == OBJECT_TYPE_UNDEFINED)
        {
            yyerrorf("其未有所指\n");
            return (Object){ .type = OBJECT_TYPE_UNDEFINED };
        }
        return parser_cloneObject(&ctx->last_result);
    }

    static bool parser_finishValueData(ValueData* valueData, const YYLTYPE* loc)
    {
        return object_ValueDataListAddDefaults(valueData, loc);
    }

    /* 把單一 obj 包成 ValueData */
    static bool parser_singleValueData(Object* obj, const YYLTYPE* loc, ValueData* valueData)
    {
        if (object_ValueDataListCreate(object_getValueType(obj), NULL, valueData))
            return true;
        return object_ValueDataListAdd(valueData, obj, loc);
    }

    static void parser_activateValueData(ValueData valueData)
    {
        activeValueDataStorage = valueData;
        activeValueData = &activeValueDataStorage;
    }

    static void parser_clearActiveValueData()
    {
        object_ValueDataListFree(&activeValueDataStorage);
        activeValueDataStorage = (ValueData){0};
        activeValueData = NULL;
    }

    /* 從 valueData 中 pop 一個值出來，如果不止一個就噴錯 */
    static Object parser_popSingleValue(ValueData* valueData, const YYLTYPE* loc)
    {
        Object* obj = object_ValueDataListPop(valueData);
        if (!obj)
        {
            yyerrorlf("此處須得一值，然術無所得\n", loc);
            return (Object){ .type = OBJECT_TYPE_UNDEFINED };
        }

        Object result = *obj;
        free(obj);
        if (valueData->valueList.length > 0)
            yyerrorlf("此處只可用一值\n", loc);
        return result;
    }

    static void parser_setLastFromValueData(ValueData* valueData)
    {
        if (valueData->valueList.length != 1)
            return;
        const LinkedListNode* node = valueData->valueList.head->next;
        parser_setLastResult(node->value);
    }
%}

%define parse.error custom
%locations

/* union 宣告 */
%union {
    ObjectType var_type;
    bool b_var;
    ScientificNotation n_var;
    char *s_var;
    Object obj_val;
    ValueData val_data;
    FuncCallInfo* func_call;
    bool exp_left;
    ExpOp exp_op;
}

/* tokens */
%token COMMENT
%token HERE_ARE HERE_IS_A SAID NAME_IT
%token PRINT TO_CALL
%token RETURN
%token FUNC_BEGIN TO_PERFORM_FUNC REQUIRE_ARGS FUNC_END FUNC_END_FOR
%token IF ELSE_IF ELSE WHILE_TRUE FOR TIMES BREAK END
%token PAST TOPIC SET ITS IS_THUS
%token THOSE TAKE PUSH CALL INDEX LENGTH

%token <n_var> NUMBER_LIT
%token <b_var> BOOL_LIT
%token <var_type> VAR_TYPE VAR_TYPE_FUNC
%token <s_var> STR_LIT IDENT
%token <exp_left> EXP_PREPOSITION
%token <exp_op> EXP_MATH_OP EXP_MATH_MOD_OP EXP_LOGIC_OP EXP_BINARY_LOGIC_OP

/* 優先序 */
%left EXP_BINARY_LOGIC_OP
%left EXP_LOGIC_OP
%nonassoc VALUE_DONE
%nonassoc ITS NUMBER_LIT BOOL_LIT STR_LIT IDENT
%left EXP_MATH_OP EXP_MATH_MOD_OP
%left INDEX LENGTH TAKE

/* nonterminal types */
%type <val_data> CreateValueDataListStmt ValueDataStmt FunctionCallStmt
%type <obj_val> ExpressionChainStmt ExpressionStmt ExpressionNextStmt
%type <obj_val> ValueStmt LitOrVarStmt ValueLiteralOrLastStmt ValueLiteralStmt VariableStmt
%type <obj_val> ValueStmtNoTake PostfixValueStmt ValueOperandStmt TakeCallValueStmt

/* return 優先序處理 */
%nonassoc LOWER_THAN_EXPR
%nonassoc RETURN

%start Program

%%

/* ==================== 語法規則 ==================== */

Program
    : GlobalScopeStmt
;

GlobalScopeStmt
    : BodyListStmt
;

BodyListStmt
    : BodyListStmt BodyStmt
    | 
;

BodyStmt
    : COMMENT STR_LIT   { free($2); }
    | OperationStmt
    | ConditionStmt
    | FunctionStmt
;

/* ---------- 函式定義 ---------- */

FunctionStmt
    : HERE_ARE NUMBER_LIT VAR_TYPE_FUNC NAME_IT IDENT
    {
        Object funcObj = func_define(&$2, $5);
        free($5);
        if (funcObj.type == OBJECT_TYPE_UNDEFINED)
            YYABORT;
        $<obj_val>$ = funcObj;
    }
    TO_PERFORM_FUNC FunctionArgsStmt FUNC_BEGIN
    {
        if (func_defineBody())
            YYABORT;
    }
    BodyListStmt FUNC_END_FOR IDENT FUNC_END
    {
        if (func_defineBodyEnd(&$<obj_val>6, $13))
        {
            free($13);
            YYABORT;
        }
        free($13);
    }
;

FunctionArgsStmt
    : 
    | REQUIRE_ARGS FunctionArgListStmt
;

FunctionArgListStmt
    : NUMBER_LIT VAR_TYPE
    {
        activeParamType = $2;
    }
    FunctionArgNameList
    | FunctionArgListStmt NUMBER_LIT VAR_TYPE
    {
        activeParamType = $3;
    }
    FunctionArgNameList
;

FunctionArgNameList
    : SAID IDENT
    {
        if (func_defineAddParam(activeParamType, $2))
        {
            free($2);
            YYABORT;
        }
        free($2);
    }
    | FunctionArgNameList SAID IDENT
    {
        if (func_defineAddParam(activeParamType, $3))
        {
            free($3);
            YYABORT;
        }
        free($3);
    }
;

/* ---------- 控制流 ---------- */

ConditionStmt
    : WHILE_TRUE
    {
        if (code_whileLoopStart())
            YYABORT;
    }
    BodyListStmt END
    {
        if (code_whileLoopEnd(NULL))
            YYABORT;
    }
    | FOR ValueStmt TIMES
    {
        if (code_forLoop(&$2))
            YYABORT;
    }
    BodyListStmt END
    {
        if (code_forLoopEnd(NULL))
            YYABORT;
    }
    | IF ExpressionChainStmt TOPIC
    {
        if (code_if(&$2))
            YYABORT;
    }
    BodyListStmt ElseIfListStmt ElseStmt END
    {
        if (code_ifEnd())
            YYABORT;
    }
;

ElseIfListStmt
    : 
    | ElseIfListStmt ELSE_IF
    {
        if (code_elseIfLabel())
            YYABORT;
    }
    ExpressionChainStmt TOPIC
    {
        if (code_elseIf(&$4))
            YYABORT;
    }
    BodyListStmt
;

ElseStmt
    :
    | ELSE
    {
        if (code_else())
            YYABORT;
    }
    BodyListStmt
;

/* ---------- 操作 ---------- */

OperationStmt
    : ValueDataStmt /* ValueData 命名 */
    {
        if (parser_finishValueData(&$1, &@1))
            YYABORT;
        parser_activateValueData($1);
    }
    NAME_IT VariableDefineStmt
    {
        parser_clearActiveValueData();
    }
    
    | ValueDataStmt PRINT /* ValueData 輸出 */
    {
        if (parser_finishValueData(&$1, &@1))
            YYABORT;
        if (code_stdoutPrint(&$1, true))
            YYABORT;
        object_ValueDataListFree(&$1);
    }
    
    | ValueDataStmt RETURN /* ValueData 回傳 */
    {
        if (parser_finishValueData(&$1, &@1))
            YYABORT;
        if (code_returnValue(&$1))
            YYABORT;
    }
    
    | FunctionCallStmt PRINT /* 函式呼叫結果 -> 輸出 */
    {
        if (code_stdoutPrint(&$1, true))
            YYABORT;
        object_ValueDataListFree(&$1);
    }
    
    | FunctionCallStmt /* 函式呼叫結果 -> 命名 */
    {
        parser_activateValueData($1);
    }
    NAME_IT VariableDefineStmt
    {
        parser_clearActiveValueData();
    }
    
    | FunctionCallStmt RETURN /* 函式呼叫結果 -> 回傳 */
    {
        if (code_returnValue(&$1))
            YYABORT;
    }
    
    | FunctionCallStmt %prec LOWER_THAN_EXPR /* 函式呼叫結果 -> 丟掉 */
    {
        object_ValueDataListFree(&$1);
    }
    
    | ValueStmt PRINT /* 單一值 -> 輸出 */
    {
        ValueData valueData;
        if (parser_singleValueData(&$1, &@1, &valueData))
            YYABORT;
        if (code_stdoutPrint(&valueData, true))
            YYABORT;
        object_ValueDataListFree(&valueData);
        object_free(&$1);
    }
    
    | ValueStmt /* 單一值 -> 命名 */
    {
        if (parser_singleValueData(&$1, &@1, &activeValueDataStorage))
            YYABORT;
        activeValueData = &activeValueDataStorage;
    }
    NAME_IT VariableDefineStmt
    {
        parser_clearActiveValueData();
        object_free(&$1);
    }
    
    | ValueStmt RETURN /* 單一值 -> 回傳 */
    {
        if (code_return(&$1))
            YYABORT;
        object_free(&$1);
    }
    
    | ExpressionChainStmt PAST VariableStmt TOPIC SET ValueStmt IS_THUS /* 有 expression 的賦值 */
    {
        YYLTYPE oldLoc = yylloc;
        yylloc = @3;
        bool failed = code_assign(&$3, &$6);
        yylloc = oldLoc;
        if (failed)
            YYABORT;
        object_free(&$1);
    }
    
    | PAST VariableStmt TOPIC SET ValueStmt IS_THUS /* 直接賦值 */
    {
        if (code_assign(&$2, &$5))
            YYABORT;
    }
    
    | PUSH VariableStmt /* push 陣列 */
    {
        activeArray = $2;
    }
    PushItemList
    {
        object_free(&activeArray);
        activeArray = (Object){ .type = OBJECT_TYPE_UNDEFINED };
    }
    | BREAK
    {
        if (code_break())
            YYABORT;
    }

    | RETURN ValueStmt %prec LOWER_THAN_EXPR /* return 放前面的寫法 */
    {
        if (code_return(&$2))
            YYABORT;
        object_free(&$2);
    }
;

/* 建立 ValueData list */
CreateValueDataListStmt
    : HERE_IS_A VAR_TYPE
    {
        if (object_ValueDataListCreate($2, NULL, &$$))
            YYABORT;
    }
    | HERE_ARE NUMBER_LIT VAR_TYPE
    {
        if (object_ValueDataListCreate($3, &$2, &$$))
            YYABORT;
    }
;

ValueDataStmt
    : CreateValueDataListStmt
    {
        $$ = $1;
    }
    | ValueDataStmt SAID ValueStmtNoTake
    {
        $$ = $1;
        if (object_ValueDataListAdd(&$$, &$3, &@3))
            YYABORT;
        object_free(&$3);
    }
    | ValueDataStmt LitOrVarStmt
    {
        $$ = $1;
        if (object_ValueDataListAdd(&$$, &$2, &@2))
            YYABORT;
        object_free(&$2);
    }
;

/* 定義變數名稱 */
VariableDefineStmt
    : IDENT
    {
        if (!activeValueData || code_createVariable(activeValueData, $1))
            YYABORT;
    }
    | VariableDefineStmt SAID IDENT
    {
        if (!activeValueData || code_createVariable(activeValueData, $3))
            YYABORT;
    }
;

PushItemList
    : EXP_PREPOSITION ValueStmt
    {
        YYLTYPE oldLoc = yylloc;
        yylloc = @2;
        bool failed = code_arrayPush(&activeArray, &$2, &@2);
        yylloc = oldLoc;
        if (failed)
            YYABORT;
    }
    | PushItemList EXP_PREPOSITION ValueStmt
    {
        YYLTYPE oldLoc = yylloc;
        yylloc = @3;
        bool failed = code_arrayPush(&activeArray, &$3, &@3);
        yylloc = oldLoc;
        if (failed)
            YYABORT;
    }
;

/* ---------- 函式呼叫 ---------- */

FunctionCallStmt
    : CALL VariableStmt
    {
        activeFuncObj = $2;
        activeFuncCall = func_callInit(&activeFuncObj);
        if (!activeFuncCall)
            YYABORT;
    }
    FunctionCallArgsStmt
    {
        $$ = (ValueData){ .valueType = OBJECT_TYPE_UNDEFINED, .count = 0 };
        func_call(activeFuncCall, &activeFuncObj, &$$, &@1);
        parser_setLastFromValueData(&$$);
        activeFuncCall = NULL;
        object_free(&activeFuncObj);
        activeFuncObj = (Object){ .type = OBJECT_TYPE_UNDEFINED };
    }
;

FunctionCallArgsStmt
    : 
    | FunctionCallArgsStmt EXP_PREPOSITION ValueStmt
    {
        if (func_callArgAdd(activeFuncCall, &$3, &@3))
            YYABORT;
    }
;

/* ---------- 運算式 ---------- */

ExpressionChainStmt
    : ExpressionStmt
    {
        $$ = $1;
    }
    | ExpressionChainStmt ExpressionNextStmt
    {
        object_free(&$1);
        $$ = $2;
    }
;

ExpressionStmt 
    : EXP_MATH_OP ValueOperandStmt EXP_PREPOSITION ValueOperandStmt /* 數學運算 */
    {
        $$ = code_expression($1, $3, &$2, &$4, &@2, &@4);
        if ($$.type == OBJECT_TYPE_UNDEFINED)
            YYABORT;
        parser_setLastResult(&$$);
    }
    
    | EXP_MATH_OP ValueOperandStmt EXP_PREPOSITION ValueOperandStmt EXP_MATH_MOD_OP /* 數學運算 + mod */
    {
        $$ = code_expressionMod($1, $5, $3, &$2, &$4, &@1, &@5);
        if ($$.type == OBJECT_TYPE_UNDEFINED)
            YYABORT;
        parser_setLastResult(&$$);
    }
    
    | ValueOperandStmt EXP_LOGIC_OP ValueOperandStmt /* 邏輯運算 */
    {
        $$ = code_expression($2, true, &$1, &$3, &@1, &@3);
        if ($$.type == OBJECT_TYPE_UNDEFINED)
            YYABORT;
        parser_setLastResult(&$$);
    }
    
    | THOSE PostfixValueStmt EXP_LOGIC_OP ValueOperandStmt /* THOSE + 邏輯 */
    {
        $$ = code_expression($3, true, &$2, &$4, &@2, &@4);
        if ($$.type == OBJECT_TYPE_UNDEFINED)
            YYABORT;
        parser_setLastResult(&$$);
    }
    
    | THOSE PostfixValueStmt PostfixValueStmt EXP_BINARY_LOGIC_OP /* THOSE + binary logic */
    {
        $$ = code_expression($4, true, &$2, &$3, &@2, &@3);
        if ($$.type == OBJECT_TYPE_UNDEFINED)
            YYABORT;
        parser_setLastResult(&$$);
    }
;

ExpressionNextStmt
    : EXP_MATH_OP ValueOperandStmt EXP_PREPOSITION ValueOperandStmt
    {
        $$ = code_expressionChain($1, $3, &$2, &$4, &@2, &@4);
        if ($$.type == OBJECT_TYPE_UNDEFINED)
            YYABORT;
        parser_setLastResult(&$$);
    }
    | EXP_MATH_OP ValueOperandStmt EXP_PREPOSITION ValueOperandStmt EXP_MATH_MOD_OP
    {
        $$ = code_expressionChainMod($1, $5, $3, &$2, &$4, &@1, &@5);
        if ($$.type == OBJECT_TYPE_UNDEFINED)
            YYABORT;
        parser_setLastResult(&$$);
    }
;

/* ---------- 值相關 ---------- */

ValueLiteralOrLastStmt
    : ValueLiteralStmt  { $$ = $1; }
    | ITS
    {
        $$ = parser_getLastResult();
        if ($$.type == OBJECT_TYPE_UNDEFINED)
            YYABORT;
    }
;

ValueStmt
    : TakeCallValueStmt   { $$ = $1; }
    | ValueStmtNoTake     { $$ = $1; }
;

ValueStmtNoTake
    : ExpressionChainStmt %prec VALUE_DONE  { $$ = $1; }
    | ValueOperandStmt                      { $$ = $1; }
    | THOSE PostfixValueStmt %prec VALUE_DONE  { $$ = $2; }
;

TakeCallValueStmt
    : ExpressionChainStmt TAKE NUMBER_LIT TO_CALL VariableStmt
    {
        ValueData valueData;
        if (parser_singleValueData(&$1, &@1, &valueData))
            YYABORT;
        if (func_takeAndCall(&$3, &$5, &valueData, &@4))
            YYABORT;
        $$ = parser_popSingleValue(&valueData, &@4);
        object_ValueDataListFree(&valueData);
        object_free(&$1);
        object_free(&$5);
        if ($$.type == OBJECT_TYPE_UNDEFINED)
            YYABORT;
        parser_setLastResult(&$$);
    }
    | ValueDataStmt TAKE NUMBER_LIT TO_CALL VariableStmt
    {
        if (parser_finishValueData(&$1, &@1))
            YYABORT;
        if (func_takeAndCall(&$3, &$5, &$1, &@4))
            YYABORT;
        $$ = parser_popSingleValue(&$1, &@4);
        object_ValueDataListFree(&$1);
        object_free(&$5);
        if ($$.type == OBJECT_TYPE_UNDEFINED)
            YYABORT;
        parser_setLastResult(&$$);
    }
;

ValueOperandStmt
    : PostfixValueStmt %prec VALUE_DONE  { $$ = $1; }
;

PostfixValueStmt
    : LitOrVarStmt  { $$ = $1; }
    | PostfixValueStmt LENGTH
    {
        $$ = code_getLength(&$1, &@1);
        if ($$.type == OBJECT_TYPE_UNDEFINED)
            YYABORT;
    }
    | PostfixValueStmt INDEX ValueOperandStmt
    {
        YYLTYPE oldLoc = yylloc;
        yylloc = @3;
        $$ = object_getIndex(&$1, &$3, &@1, &@3);
        yylloc = oldLoc;
        object_free(&$1);
        object_free(&$3);
        if ($$.type == OBJECT_TYPE_UNDEFINED)
            YYABORT;
    }
;

LitOrVarStmt
    : ValueLiteralOrLastStmt  { $$ = $1; }
    | VariableStmt             { $$ = $1; }
;

ValueLiteralStmt
    : NUMBER_LIT
    {
        $$ = object_createNumber(&$1);
        if ($$.type == OBJECT_TYPE_UNDEFINED)
            YYABORT;
    }
    | BOOL_LIT  { $$ = object_createBool($1); }
    | STR_LIT   { $$ = object_createStr($1); }
;

VariableStmt
    : IDENT
    {
        $$ = scope_findSymbol($1);
        free($1);
        if ($$.type == OBJECT_TYPE_UNDEFINED)
            YYABORT;
    }
;

%%

#include "compiler.h"
