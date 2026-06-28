/* Definition section */
%option yymore
%{
    #include <stdlib.h>
    #include <string.h>
    #include <utf8.c/utf8.h>
    #include "chinese_number.h"
    #include "compiler_util.h"

    #define YY_NO_UNPUT
    #define YY_NO_INPUT

    /*
     * yycolumnUtf8: current UTF-8 character column (1-based).
     * yylengUtf8: UTF-8 character length of current matched token.
     * yytokenLine: current line number for token output.
     */
    int yycolumnUtf8, yylengUtf8, yytokenLine = 1;
    int tokenStartLine, tokenStartColumn;
    /* UTF-8 wrapper of yytext for correct character counting/slicing. */
    utf8_string yytextUtf8;

    static inline void updateNewline() {
        /* Move to next line and reset column to line start. */
        yytokenLine++;
        yycolumnUtf8 = 1;
        // printf("[updateNewline] %d:1: NEWLINE\n", yytokenLine);
    }

    /* Calculates UTF-8 character length to update the column counters */
    static inline void processUtf8Char() {
        yytextUtf8 = make_utf8_string(yytext);

        // printf("[processUtf8Char] raw bytes: ");
        // for (int i = 0; i < yyleng; i++) {
        //     printf("\\x%02X", (unsigned char)yytext[i]);
        // }

        // printf(" | text='");
        // fwrite(yytext, 1, yyleng, stdout);
        // printf("'\n");

        if (yytextUtf8.str) {
            /* Use UTF-8 character count (not byte count) for column update. */
            yylengUtf8 = utf8_char_count(yytextUtf8);
            yycolumnUtf8 += yylengUtf8;
            // printf("[processUtf8Char] column: %d, length: %d, line: %d\n", yycolumnUtf8, yylengUtf8, yytokenLine);
            // printf("[processUtf8Char] %d:%d: TOKEN '%s' (UTF-8 chars: %d)\n", yytokenLine, yycolumnUtf8 - yylengUtf8 + 1, yytext, yylengUtf8);
        }
    }

    /* Appends the next matched token and reverting the column counters to the start of the string */
    static inline void yymore_utf8() {
        yymore();
        if (yytextUtf8.str) {
            /* yymore() appends next match, so roll back to token start column. */
            yycolumnUtf8 -= yylengUtf8;
            // printf("[yymore_utf8] %d:%d: yymore() called (UTF-8 chars: %d)\n", yytokenLine, yycolumnUtf8 + 1, yylengUtf8);
        }
    }

    /* Run for every matched rule before action code. */
    #define YY_USER_ACTION \
        processUtf8Char();

    /* Token start column = current column - token length + 1. */
    #define PRINT_TOKEN(format, ...) printf("%d:%d: " format "\n", yytokenLine, yycolumnUtf8 - yylengUtf8, __VA_ARGS__)

    #define PRINT_TOKEN_AT(line, col, format, ...) \
        printf("%d:%d: " format "\n", line, col, __VA_ARGS__)

    /* Extracts string from the current token by specified padding */
    char* trimStringToken(int paddLen) {
        /* Remove paddLen bytes from both sides, then copy into heap buffer. */
        int totalLen = strlen(yytext);
        /* paddLen is one-side punctuation byte length (e.g. "「" is 3 bytes). */
        int contentLen = totalLen - (paddLen * 2); 
        // printf("[trimStringToken] totalLen=%d, paddLen=%d, contentLen=%d\n", totalLen, paddLen, contentLen);
        
        if (contentLen < 0) contentLen = 0;

        // print the start and end of the raw token for debugging
        // printf("[trimStringToken] raw token start: '");
        // fwrite(yytext, 1, paddLen, stdout);
        // printf("', content: '");
        // fwrite(yytext + paddLen, 1, contentLen, stdout);
        // printf("', raw token end: '");
        // fwrite(yytext + paddLen + contentLen, 1, paddLen, stdout);
        // printf("'\n");  

        char* cache = malloc((contentLen + 1) * sizeof(char));
        memcpy(cache, yytext + paddLen, contentLen);
        cache[contentLen] = '\0';
        // printf("[trimStringToken] raw='%s', trimmed='%s'\n", yytext, cache);
        return cache;
    }
%}

/* Define regular expression label */
digit ("零"|"一"|"二"|"兩"|"三"|"四"|"五"|"六"|"七"|"八"|"九"|"十"|"百"|"千"|"萬"|"億")

UTF8_BOM "\357\273\277"

ASCII   [\x00-\x7f]
U       [\x80-\xbf]

B2      [\xC2-\xDF]{U}
B3_1    \xE0[\xA0-\xBF]{U}
B3_2    [\xE1-\xEC]{U}{U}
B3_3    \xED[\x80-\x9F]{U}
B3_4    [\xEE-\xEF]{U}{U}
B4_1    \xF0[\x90-\xBF]{U}{U}
B4_2    [\xF1-\xF3]{U}{U}{U}
B4_3    \xF4[\x80-\x8F]{U}{U}

/* ALL UTF-8 https://www.w3.org/2005/03/23-lex-U#charRange
  {ASCII}
| ([\xC2-\xDF] {U})
| ( \xE0       [\xA0-\xBF]{U})
| ([\xE1-\xEC] {U}{U})
| ( \xED       [\x80-\x9F]{U})
| ([\xEE-\xEF] {U}{U})
| ( \xF0       [\x90-\xBF]{U}{U})
| ([\xF1-\xF3] {U}{U}{U})
| ( \xF4       [\x80-\x8F]{U}{U})
*/

ALL_UTF8 {ASCII}|{B2}|{B3_1}|{B3_2}|{B3_3}|{B3_4}|{B4_1}|{B4_2}|{B4_3}

B3_2_EXCLUDE_QUO ([\xE1-\xE2]{U}{U})|(\xE3\x80[\x80-\x8C\x8E-\xBF])|(\xE3[\x81-\xBF]{U})|([\xE4-\xEC]{U}{U})

EXCLUDE_QUO [\x20-\x7E]|{B2}|{B3_1}|{B3_2_EXCLUDE_QUO}|{B3_3}|{B3_4}|{B4_1}|{B4_2}|{B4_3}

%option yylineno
%x IDENT_CON
%x STR_CON


 /* Rules section */
%%

"「「" { 
    BEGIN(STR_CON); 
    tokenStartLine = yytokenLine;
    tokenStartColumn = yycolumnUtf8 - 2;
    yymore_utf8(); 
}
<STR_CON>"」」" { 
    BEGIN(INITIAL); 
    char* token = trimStringToken(6);
    PRINT_TOKEN_AT(tokenStartLine, tokenStartColumn,
        "STR_LIT \"%s\"",
        token
    );
    free(token);
}
<STR_CON>\r?\n      { yymore_utf8(); updateNewline(); }
<STR_CON>{EXCLUDE_QUO}+ { yymore_utf8(); }
<STR_CON>"「"|"」"    { yymore_utf8(); }


"「"        { BEGIN(IDENT_CON); yymore_utf8(); }
<IDENT_CON>"」"    {
    BEGIN(INITIAL);
    char* token = trimStringToken(3);
    PRINT_TOKEN("IDENT '%s'", token);
    free(token);
}
<IDENT_CON>\r?\n    { yymore_utf8(); }
<IDENT_CON>{EXCLUDE_QUO}+    { yymore_utf8(); }

[ \t]+      {}
\r?\n       { updateNewline(); }
{UTF8_BOM}  { 
    // printf("[compiler.l] Detected UTF-8 BOM, skipping...\n");
    // updateNewline(); /* Skip UTF-8 BOM */ 
}

{digit}+(·{digit}+)? { /* use chinese_number.h to parse the number */ 
    ScientificNotation sci;
    if (!chineseToArabic(yytext, &sci)) {
        char* val = sciToStr(&sci);
        double tempVal = atof(val);
        PRINT_TOKEN("NUMBER_LIT %g", tempVal);
        free(val);
    }
}

"長" { PRINT_TOKEN("VAR_TYPE %s", yytext); }
"數" { PRINT_TOKEN("VAR_TYPE %s", yytext); }
"言" { PRINT_TOKEN("VAR_TYPE %s", yytext); }
"爻" { PRINT_TOKEN("VAR_TYPE %s", yytext); }
"元" { PRINT_TOKEN("VAR_TYPE %s", yytext); }
"列" { PRINT_TOKEN("VAR_TYPE %s", yytext); }
"術" { PRINT_TOKEN("VAR_TYPE_FUNC %s", yytext); }
"陽" { PRINT_TOKEN("BOOL_LIT true", yytext); }
"陰" { PRINT_TOKEN("BOOL_LIT false", yytext); }
"。" { }

"有" { PRINT_TOKEN("HERE_IS_A %s", yytext); }
"吾有"|"今有" { PRINT_TOKEN("HERE_ARE %s", yytext); }
"名之曰" { PRINT_TOKEN("NAME_IT %s", yytext); }
"曰" { PRINT_TOKEN("SAID %s", yytext); }
"昔之" { PRINT_TOKEN("PAST %s", yytext); }
"者" { PRINT_TOKEN("TOPIC %s", yytext); }
"今" { PRINT_TOKEN("SET %s", yytext); }
"其" { PRINT_TOKEN("ITS %s", yytext); }
"是矣" { PRINT_TOKEN("IS_THUS %s", yytext); }

"加" { PRINT_TOKEN("EXP_MATH +", yytext); }
"減" { PRINT_TOKEN("EXP_MATH -", yytext); }
"乘" { PRINT_TOKEN("EXP_MATH *", yytext); }
"除" { PRINT_TOKEN("EXP_MATH /", yytext); }
"所餘幾何" { PRINT_TOKEN("EXP_MATH_OP \%", yytext); }
"於" { PRINT_TOKEN("<-", yytext); }
"以" { PRINT_TOKEN("->", yytext); }
"中有陽乎" { PRINT_TOKEN("EXP_LOGIC ||", yytext); }
"中無陰乎" { PRINT_TOKEN("EXP_LOGIC &&", yytext); }
"大於" { PRINT_TOKEN("EXP_LOGIC >", yytext); }
"小於" { PRINT_TOKEN("EXP_LOGIC <", yytext); }
"不大於" { PRINT_TOKEN("EXP_LOGIC <=", yytext); }
"不小於" { PRINT_TOKEN("EXP_LOGIC >=", yytext); }
"等於" { PRINT_TOKEN("EXP_LOGIC ==", yytext); }
"不等於" { PRINT_TOKEN("EXP_LOGIC !=", yytext); }


"若" { PRINT_TOKEN("IF %s", yytext); }
"或若" { PRINT_TOKEN("ELSE_IF %s", yytext); }
"若非" { PRINT_TOKEN("ELSE %s", yytext); }
"為是" { PRINT_TOKEN("FOR %s", yytext); }
"遍" { PRINT_TOKEN("TIMES %s", yytext); }
"恆為是" { PRINT_TOKEN("WHILE_TRUE %s", yytext); }
"乃止" { PRINT_TOKEN("BREAK %s", yytext); }
"乃得" { PRINT_TOKEN("RETURN %s", yytext); }
"云云"|"也"|"矣" { PRINT_TOKEN("END %s", yytext); }

"欲行是術" { PRINT_TOKEN("TO_PERFORM_FUNC %s", yytext); }
"必先得" { PRINT_TOKEN("REQUIRE_ARGS %s", yytext); }
"乃行是術曰"|"乃是術曰" { PRINT_TOKEN("FUNC_BEGIN %s", yytext); }
"是謂" { PRINT_TOKEN("FUNC_END_FOR %s", yytext); }
"之術也" { PRINT_TOKEN("FUNC_END %s", yytext); }
"施" { PRINT_TOKEN("CALL %s", yytext); }

"之" { PRINT_TOKEN("INDEX %s", yytext); }
"充" { PRINT_TOKEN("PUSH %s", yytext); }
"之長" { PRINT_TOKEN("LENGTH %s", yytext); }
"書之" { PRINT_TOKEN("PRINT %s", yytext); }
"夫" { PRINT_TOKEN("THOSE %s", yytext); }
"取" { PRINT_TOKEN("TAKE %s", yytext); }
"注曰"|"疏曰"|"批曰" { PRINT_TOKEN("COMMENT %s", yytext); }


<<EOF>>     { yyterminate(); }

{ALL_UTF8} { PRINT_TOKEN("UNKNOWN CHAR %s", yytext); }
. { PRINT_TOKEN("UNKNOWN CHAR %s", yytext); }

%%
/*  C Code section */
int yywrap(void) {
    return 1;
}