import TestKit

runTests([fieldGrammarTests, typeCardSchemaTests, grammarTests, methodGrammarTests, callGrammarTests, ruleGrammarTests, ruleTests, modelTests, lookTests, commandTests, titleFieldTests, kitTests, lineTests, wholeLineTests, keyTests, foldTests, tabTests, typedKeyTests, keyLookTests, cardTests, sqlReaderTests, sqlPasteTests, yamlTests, openAPIReaderTests, apiTests, apiStructureTests, apiPathTests, rowItemTests, relationTests, rowDragTests, roomTests, roomBesideTests, agentTests, apiChangeTests, rowPanelTests, classTests, diffTests, markTests], afterEach: releaseKitPasteboards)
