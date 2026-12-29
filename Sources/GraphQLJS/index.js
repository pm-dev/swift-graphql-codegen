import {
  Kind,
  Source,
  parse,
  print,
  visit,
  validate,
  validateSchema,
  buildClientSchema,
  buildSchema,
  getIntrospectionQuery,
  getLocation,
  GraphQLError,
  introspectionFromSchema,
  NoDeprecatedCustomRule,
  stripIgnoredCharacters,
} from 'graphql';

function execute(operation) {
  try {
    return { status: 'success', value: operation() };
  } catch (error) {
    return { status: 'invalidInput', message: String(error) };
  }
}

function printDefaultValue(value) {
  // Swift renders defaults in single-line comments. Preserve newlines as escapes.
  const literal = visit(value, {
    StringValue(node) {
      if (node.block) return { ...node, block: false };
    },
  });
  return print(literal);
}

export function parseGraphQL(query) {
  return execute(() => {
    const document = parse(query);
    for (const definition of document.definitions) {
      for (const variable of definition.variableDefinitions ?? []) {
        if (variable.defaultValue) {
          variable.defaultValue = printDefaultValue(variable.defaultValue);
        }
      }
    }
    return JSON.stringify(document);
  });
}

function validationSource({ file, text, rewritten, insertions = [] }) {
  const original = new Source(text, file);
  const document = parse(rewritten == null ? original : new Source(rewritten, file));
  // Each offset is relative to the original source. Map generated selections
  // to the point where they were inserted.
  insertions.sort((a, b) => a.offset - b.offset);
  function originalOffset(position) {
    for (const { offset, length } of insertions) {
      if (position <= offset) break;
      position = Math.max(offset, position - length);
    }
    return position;
  }

  const definitions = new Map();
  for (const definition of document.definitions) {
    definitions.set(originalOffset(definition.loc.start), definition);
  }
  return {
    definitions,
    location: (start) => ({ file, ...getLocation(original, originalOffset(start)) }),
  };
}

export function validateDocuments(groups, JSONSchemaString, sources) {
  return execute(() => {
    const schema = buildClientSchema(JSON.parse(JSONSchemaString));
    const byFile = new Map(sources.map((source) => [source.file, validationSource(source)]));
    const parsedDefinition = ({ file, start }) => byFile.get(file).definitions.get(start);
    function validationIssue(error) {
      const locations = error.nodes?.map(({ loc }) => byFile.get(loc.source.name).location(loc.start));
      return { message: error.message, locations };
    }
    return JSON.stringify(
      groups.map((group) => {
        const document = {
          kind: Kind.DOCUMENT,
          definitions: group.map(parsedDefinition),
        };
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
      documents.map((document) => validate(schema, parse(document), rules)),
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
