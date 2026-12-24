import {
  concatAST,
  parse,
  validate,
  validateSchema,
  buildClientSchema,
  buildSchema,
  getIntrospectionQuery,
  GraphQLError,
  introspectionFromSchema,
  NoDeprecatedCustomRule,
  stripIgnoredCharacters,
} from 'graphql';
import './abort-controller.js';

function execute(operation) {
  try {
    return { status: 'success', value: operation() };
  } catch (error) {
    return { status: 'invalidInput', message: String(error) };
  }
}

// Each codegen run has its own JSContext. Reuse the original ASTs through validation.
const parsedDocuments = new Map();

export function parseGraphQL(query) {
  return execute(() => {
    const document = parse(query);
    parsedDocuments.set(query, document);
    return JSON.stringify(document);
  });
}

function parsedDocument(source) {
  return parsedDocuments.get(source) ?? parse(source);
}

export function validateBatch(documents, JSONSchemaString) {
  return execute(() => {
    const schema = buildClientSchema(JSON.parse(JSONSchemaString));
    const batch = concatAST(documents.map(parsedDocument));
    parsedDocuments.clear();
    return JSON.stringify(validate(schema, batch).length === 0);
  });
}

export function validateOperations(operations, JSONSchemaString) {
  return execute(() => {
    const schema = buildClientSchema(JSON.parse(JSONSchemaString));
    return JSON.stringify(
      operations.map((operation) => validate(schema, parse(operation))),
    );
  });
}

function deprecatedDirectivesRule(context) {
  return {
    Directive(node) {
      const directive = context.getDirective();
      if (directive?.deprecationReason != null) {
        context.reportError(
          new GraphQLError(
            `The directive "${directive}" is deprecated. ${directive.deprecationReason}`,
            { nodes: node },
          ),
        );
      }
    },
  };
}

export function findDeprecatedUsages(
  documents,
  JSONSchemaString,
  excludeDeprecated,
) {
  return execute(() => {
    const schema = buildClientSchema(JSON.parse(JSONSchemaString));
    const rules = [
      deprecatedDirectivesRule,
      excludeDeprecated
        ? NoDeprecatedCustomRule
        : (context) => ({ Argument: NoDeprecatedCustomRule(context).Argument }),
    ];
    return JSON.stringify(
      documents.map((document) => validate(schema, parsedDocument(document), rules)),
    );
  });
}

export function introspectionQuery() {
  return execute(() => stripIgnoredCharacters(getIntrospectionQuery({
    specifiedByUrl: true,
    directiveIsRepeatable: true,
    schemaDescription: true,
    inputValueDeprecation: true,
    experimentalDirectiveDeprecation: true,
    oneOf: true,
  })));
}

export function convertSDLSchema(source) {
  return execute(() => {
    const schema = buildSchema(source);
    const errors = validateSchema(schema);
    if (errors.length) {
      throw new Error(errors.map(String).join('\n'));
    }
    return JSON.stringify(introspectionFromSchema(schema));
  });
}

export function canonicalizeDocument(document) {
  return execute(() => {
    const ast = parse(document);
    const descriptionRanges = [];
    for (const definition of ast.definitions) {
      if (
        definition.kind !== 'OperationDefinition' &&
        definition.kind !== 'FragmentDefinition'
      ) {
        continue;
      }
      if (definition.description) {
        descriptionRanges.push(definition.description.loc);
      }
      for (const variableDefinition of definition.variableDefinitions ?? []) {
        if (variableDefinition.description) {
          descriptionRanges.push(variableDefinition.description.loc);
        }
      }
    }
    let executableDocument = document;
    descriptionRanges.sort((left, right) => right.start - left.start);
    for (const range of descriptionRanges) {
      executableDocument =
        executableDocument.slice(0, range.start) +
        executableDocument.slice(range.end);
    }
    return stripIgnoredCharacters(executableDocument);
  });
}
