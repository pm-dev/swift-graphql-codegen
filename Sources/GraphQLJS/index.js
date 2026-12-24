import {
  concatAST,
  Source,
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

export function parseGraphQL(query, file) {
  return execute(() => {
    const document = parse(new Source(query, file));
    const definitions = new Map();
    for (const definition of document.definitions) {
      definitions.set(definition.loc.start, { kind: document.kind, definitions: [definition] });
    }
    parsedDocuments.set(file, { document, definitions });
    return JSON.stringify(document);
  });
}

function parsedDefinition({ file, start }) {
  return parsedDocuments.get(file).definitions.get(start);
}

function validationIssue(error) {
  // GraphQLError.toJSON omits the source of each location.
  const locations = error.locations?.map((location, index) => ({
    ...location,
    file: error.nodes[index].loc.source.name,
  }));
  return { message: error.message, locations };
}

export function validateDocuments(groups, JSONSchemaString) {
  return execute(() => {
    const schema = buildClientSchema(JSON.parse(JSONSchemaString));
    return JSON.stringify(
      groups.map((group) => {
        const document = concatAST(group.map(parsedDefinition));
        return validate(schema, document).map(validationIssue);
      }),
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
  files,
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
      files.map((file) => validate(schema, parsedDocuments.get(file).document, rules)),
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
