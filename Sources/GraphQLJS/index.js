import {
  concatAST,
  LoneAnonymousOperationRule,
  NoUnusedFragmentsRule,
  parse,
  specifiedRules,
  UniqueOperationNamesRule,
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

// Codegen creates a JSContext for each run. Keep the original ASTs until
// validation so that sending them to Swift doesn't require a second parse.
const parsedDocuments = new Map();

export function parseGraphQL(query) {
  return execute(() => {
    const document = parse(query);
    parsedDocuments.set(query, document);
    return JSON.stringify(document);
  });
}

export function validateOperations(documents, JSONSchemaString) {
  return execute(() => {
    const schema = buildClientSchema(JSON.parse(JSONSchemaString));
    return JSON.stringify(
      documents.map((document) => validate(schema, parse(document))),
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

// Each request contains one operation and only its reachable fragments.
// These three rules already hold for every request by construction.
const operationRules = specifiedRules.filter(
  (rule) =>
    rule !== LoneAnonymousOperationRule &&
    rule !== UniqueOperationNamesRule &&
    rule !== NoUnusedFragmentsRule,
);

export function validateDocuments(
  documents,
  JSONSchemaString,
  excludeDeprecated,
) {
  return execute(() => {
    const schema = buildClientSchema(JSON.parse(JSONSchemaString));
    const deprecationRules = [
      deprecatedDirectivesRule,
      excludeDeprecated
        ? NoDeprecatedCustomRule
        : (context) => ({ Argument: NoDeprecatedCustomRule(context).Argument }),
    ];
    const parsed = documents.map(
      (source) => parsedDocuments.get(source) ?? parse(source),
    );
    parsedDocuments.clear();

    // Check each shared fragment once. For valid input with no warnings, one
    // traversal covers both validation and deprecations.
    const document = concatAST(parsed);
    function isValid(rules) {
      try {
        return validate(schema, document, rules, { maxErrors: 1 }).length === 0;
      } catch (error) {
        // A long chain of unused fragments can exhaust the combined traversal.
        // The original per-operation check only visits reachable fragments.
        if (error instanceof RangeError) return false;
        throw error;
      }
    }
    if (isValid([...operationRules, ...deprecationRules])) {
      return JSON.stringify({ operationsAreValid: true, deprecations: [] });
    }

    // A warning alone does not require revalidating every expanded operation.
    const deprecations = parsed.map((doc) =>
      validate(schema, doc, deprecationRules),
    );
    const operationsAreValid =
      deprecations.some((errors) => errors.length > 0) && isValid(operationRules);
    return JSON.stringify({ operationsAreValid, deprecations });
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
