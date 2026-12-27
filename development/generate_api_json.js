/**
 * Copyright (c) Microsoft Corporation.
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

const path = require('path');
// Adapted from microsoft/playwright v1.65.2 utils/doclint/generateApiJson.js (removed in #44244).
const PROJECT_DIR = path.resolve(process.argv[2]);
const { parseApi } = require(path.join(PROJECT_DIR, 'utils/doclint/api_parser'));

{
  const documentation = parseApi(path.join(PROJECT_DIR, 'docs', 'src', 'api'));
  documentation.setLinkRenderer(item => {
    const { clazz, param, option } = item;
    if (param)
      return `\`${param.alias}\``;
    if (option)
      return `\`${option.alias}\``;
    if (clazz)
      return `\`${clazz.name}\``;
  });
  documentation.generateSourceCodeComments();
  const result = serialize(documentation);
  console.log(JSON.stringify(result));
}

function serialize(documentation) {
  return documentation.classesArray.map(serializeClass);
}

function serializeClass(clazz) {
  const result = { name: clazz.name, spec: clazz.spec };
  if (clazz.extends)
    result.extends = clazz.extends;
  serializeLangs(clazz, result);
  if (clazz.comment)
    result.comment = clazz.comment;
  if (clazz.since)
    result.since = clazz.since;
  result.members = clazz.membersArray.map(serializeMember);
  return result;
}

function serializeMember(member) {
  const result = { ...member };
  sanitize(result);
  result.args = member.argsArray.map(serializeProperty);
  if (member.type)
    result.type = serializeType(member.type);
  serializeLangs(member, result);
  return result;
}

function serializeLangs(from, to) {
  if (!from.langs)
    return;
  to.langs = { ...from.langs };
  sanitize(to.langs);
  if (from.langs.overrides) {
    for (const key in from.langs.overrides)
      to.langs.overrides[key] = serializeMember(from.langs.overrides[key]);
  }
  if (from.langs.types) {
    for (const key in from.langs.types)
      to.langs.types[key] = serializeType(from.langs.types[key]);
  }
}

function serializeProperty(arg) {
  const result = { ...arg };
  sanitize(result);
  if (arg.type)
    result.type = serializeType(arg.type);
  serializeLangs(arg, result);
  return result;
}

function sanitize(result) {
  delete result.args;
  delete result.argsArray;
  delete result.clazz;
  delete result.enclosingMethod;
  delete result.parent;
}

function serializeType(type) {
  const result = { ...type };
  sanitize(result);
  if (type.properties)
    result.properties = type.properties.map(serializeProperty);
  if (type.union)
    result.union = type.union.map(type => serializeType(type));
  if (type.templates)
    result.templates = type.templates.map(type => serializeType(type));
  if (type.args)
    result.args = type.args.map(type => serializeType(type));
  if (type.returnType)
    result.returnType = serializeType(type.returnType);
  return result;
}
