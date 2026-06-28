//
// Created by WavJaby on 2026/3/2.
//

#include "value_data.h"

#include <string.h>

#include "compiler_util.h"

static void object_ValueDataFree(void* value) {
    object_free(value);
    free(value);
}

// linkedList_init / linkedList_addp / linkedList_deleteNode / linkedList_freeA / cloneStruct 用法：見 README.md §工具函式速查
bool object_ValueDataListCreate(ObjectType valueType, const ScientificNotation* count, ValueData* valueData) {
    linkedList_init(&valueData->valueList);
    valueData->valueType = valueType;
    valueData->count = (count != NULL) ? sciToInt32(count) : 1;
    // TODO: 驗證 count > 0，負數應呼叫 yyerrorf 並回傳 true
    if (valueData->count <= 0) {
        yyerrorf("所立之數，必大於零\n");
        return true;
    }
    return false;
}

bool object_ValueDataListAdd(ValueData* valueData, const Object* obj, const YYLTYPE* tokenLoc) {
    if ((int32_t)valueData->valueList.length >= valueData->count) {
        yyerrorlf("所予之值，過其所需\n", tokenLoc);
        return true;
    }

    ObjectType objValueType = object_getValueType(obj);
    if (objValueType == OBJECT_TYPE_UNDEFINED) return true;

    if (valueData->valueType == OBJECT_TYPE_AUTO || valueData->valueType == OBJECT_TYPE_UNDEFINED) {
        valueData->valueType = objValueType;
    } else if (valueData->valueType == OBJECT_TYPE_NUM) {
        if (!ObjectType_isNumber(objValueType)) {
            yyerrorlf("所給屬『%s』，非數也\n", tokenLoc, objectType2str[objValueType]);
            return true;
        }
    } else if (valueData->valueType == OBJECT_TYPE_STR) {
        if (objValueType != OBJECT_TYPE_STR && !ObjectType_isNumber(objValueType) && objValueType != OBJECT_TYPE_BOOL) {
            yyerrorlf("所給屬『%s』，不可作言而書之\n", tokenLoc, objectType2str[objValueType]);
            return true;
        }
    } else if (valueData->valueType != objValueType) {
        if (object_getPromotedType(valueData->valueType, objValueType) == OBJECT_TYPE_UNDEFINED) {
            yyerrorlf("所給屬『%s』與所需屬『%s』不符\n", tokenLoc,
                      objectType2str[objValueType], objectType2str[valueData->valueType]);
            return true;
        }
    }

    Object* clone = cloneStruct(Object, obj);
    // TODO: 型別相容性檢查（objValueType 與 valueData->valueType 比對）
    //       AUTO 型別應在此時確定；超過 count 上限應報錯
    if (obj->type == OBJECT_TYPE_STR && obj->value.str)
        clone->value.str = strdup(obj->value.str);
    else if (ObjectType_isNumber(obj->type) && obj->value.number)
        clone->value.number = cloneStruct(ScientificNotation, obj->value.number);
    else if (obj->type == OBJECT_TYPE_REGISTER && obj->value.symbol)
        clone->value.symbol = symbol_clone(obj->value.symbol);
    linkedList_addp(&valueData->valueList, 0, clone); // freeFlag=0：不自動 free，由 freeA(free) 統一釋放
    return false;
}

bool object_ValueDataListAddDefaults(ValueData* valueData, const YYLTYPE* tokenLoc) {
    // TODO: 根據 valueData->valueType，為剩餘空位（count - 已有元素數）補上各型別的零值
    //       使用對應的 object_create* 建值，再呼叫 object_ValueDataListAdd 加入
    while ((int32_t)valueData->valueList.length < valueData->count) {
        Object obj = {.type = OBJECT_TYPE_UNDEFINED};
        switch (valueData->valueType) {
        case OBJECT_TYPE_NUM:
        case OBJECT_TYPE_I32: {
            ScientificNotation zero = {.type = I32, .fraction = 0, .fractionLen = 1, .exp = 0};
            obj = object_createNumber(&zero);
            break;
        }
        case OBJECT_TYPE_I64: {
            ScientificNotation zero = {.type = I64, .fraction = 0, .fractionLen = 1, .exp = 0};
            obj = object_createNumber(&zero);
            break;
        }
        case OBJECT_TYPE_F64: {
            ScientificNotation zero = {.type = F64, .fraction = 0, .fractionLen = 1, .exp = 0};
            obj = object_createNumber(&zero);
            break;
        }
        case OBJECT_TYPE_BOOL:
            obj = object_createBool(false);
            break;
        case OBJECT_TYPE_STR:
            obj = object_createStr(strdup(""));
            break;
        case OBJECT_TYPE_ARRAY:
            obj = object_createArray();
            break;
        default:
            yyerrorlf("未備『%s』之預設值\n", tokenLoc, objectType2str[valueData->valueType]);
            return true;
        }

        if (object_ValueDataListAdd(valueData, &obj, tokenLoc)) {
            object_free(&obj);
            return true;
        }
        object_free(&obj);
    }
    return false;
}

Object* object_ValueDataListPop(ValueData* valueData) {
    if (valueData->valueList.length == 0)
        return NULL;
    LinkedListNode* node = valueData->valueList.head->next;
    Object* obj = node->value;
    linkedList_deleteNode(&valueData->valueList, node);
    return obj;
}

bool object_ValueDataListFree(ValueData* valueData) {
    linkedList_freeA(&valueData->valueList, object_ValueDataFree);
    return false;
}
