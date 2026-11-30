//! The shared file in Kotlin: `object Types`, `object Slots` with each
//! connection type's `ConnectionSlots` and each paged list's container
//! type's `PagedSlots`, the schema's enums as sealed interfaces and its
//! input objects as data classes, as the decide pass collected them.

use std::collections::BTreeMap;

use super::super::writer::Writer;
use super::literal::{
    Base, Converters, ValueShape, jvm_getters, key_parts, optional_value_expression, property_read,
    slot_member, string_literal, type_reference,
};
use super::{FORMAT, header};
use crate::decide::{InputField, ListShape, Shared, SlotRef};
use crate::kotlin_names::{
    UNDECLARED, enum_type_name, enum_value_name, input_field_name, input_type_name,
    one_of_case_name, slot_name, type_constant,
};
use crate::names::{guard_name, keyed_types, possible_types};
use crate::pipeline::TypeKind;

/// A connection type's cells: its edge and page info types.
pub(super) struct ConnectionTypes {
    pub edge: String,
    pub page_info: String,
}

/// The name of a connection type's `ConnectionSlots` in its slots' object:
/// `connection`, past a slot of the type's of that name.
pub(super) fn connection_member(type_name: &str, shared: &Shared) -> String {
    slots_member("connection", type_name, shared)
}

/// The name of a paged list's container type's `PagedSlots` in its slots'
/// object: `paged`, past a slot of the type's of that name.
pub(super) fn paged_member(type_name: &str, shared: &Shared) -> String {
    slots_member("paged", type_name, shared)
}

fn slots_member(wanted: &str, type_name: &str, shared: &Shared) -> String {
    let taken: Vec<String> = shared
        .slots
        .iter()
        .filter(|slot| slot.type_name == type_name)
        .map(slot_member)
        .collect();
    let mut name = wanted.to_string();
    while taken.contains(&name) {
        name.push('_');
    }
    name
}

/// The shared file of `package`: `Types`, `Slots`, the enums and the input
/// objects.
pub(super) fn shared_text(
    shared: &Shared,
    connections: &BTreeMap<String, ConnectionTypes>,
    paged: &BTreeMap<String, String>,
    converters: &Converters,
    package: Option<&str>,
    bases: &str,
) -> String {
    let mut writer = Writer::new();
    writer.line("/** Interned schema types used by this module's documents. */");
    writer.block("object Types", |writer| {
        writer.line("/** The schema's digest: pass it as the image's `version`, so an image written under another schema starts again. */");
        writer.line(format!(
            "val schemaDigest = {}",
            string_literal(&shared.schema_digest)
        ));
        writer.line("/** The format of this generated code, which the runtime that reads it declares; a runtime of another format fails to compile this line. */");
        writer.line(format!("val format = baton.Format{FORMAT}"));
        for type_name in &shared.types {
            // A root type is interned by the name the store's root record
            // has, so its slots are numbered where the root's values are.
            let interned = shared.root_names.get(type_name).unwrap_or(type_name);
            let transient = if shared.transient_types.contains(type_name) {
                ", transient = true"
            } else {
                ""
            };
            writer.line(format!(
                "val {}: TypeID = Registry.type({}{transient})",
                type_constant(type_name),
                string_literal(interned)
            ));
        }
        if !shared.transient_types.is_empty() || !shared.transient_fields.is_empty() {
            let types: Vec<String> = shared
                .transient_types
                .iter()
                .map(|name| type_constant(name))
                .collect();
            let fields: Vec<String> = shared
                .transient_fields
                .iter()
                .map(|(type_name, field)| {
                    format!("{} to {}", type_constant(type_name), string_literal(field))
                })
                .collect();
            writer.line("/** What never reaches the image: the types whose records are not written, and the root fields whose cells, keys and operations are not. */");
            writer.line(format!(
                "val transient = Transient(types = listOf({}), fields = listOf({}))",
                types.join(", "),
                fields.join(", ")
            ));
        }
        for (condition, types) in &shared.possible_sets {
            let members: Vec<String> = types.iter().map(|name| type_constant(name)).collect();
            writer.line(format!(
                "/** The types that satisfy `... on {condition}`, as the build knows them. */"
            ));
            writer.line(format!(
                "val {} = Members({}, listOf({}))",
                possible_types(condition),
                type_constant(condition),
                members.join(", ")
            ));
        }
        for (condition, types) in &shared.keyed_sets {
            let members: Vec<String> = types.iter().map(|name| type_constant(name)).collect();
            writer.line(format!(
                "/** The types that satisfy `... on {condition}` that one value keys, which a lookup without a type probes. */"
            ));
            writer.line(format!(
                "val {} = Members({}, listOf({}))",
                keyed_types(condition),
                type_constant(condition),
                members.join(", ")
            ));
        }
    });
    writer.blank();
    writer.line("/** Interned storage keys used by this module's documents. */");
    writer.block("object Slots", |writer| {
        let mut runs = by_type(&shared.slots);
        for type_name in connections.keys().chain(paged.keys()) {
            if !runs.iter().any(|(name, _)| name == type_name) {
                runs.push((type_name.as_str(), Vec::new()));
            }
        }
        runs.sort_by(|left, right| left.0.cmp(right.0));
        for (type_name, slots) in runs {
            writer.block(format!("object {}", slot_name(type_name)), |writer| {
                for slot in slots {
                    writer.line(slot_declaration(slot, shared));
                }
                if let Some(connection) = connections.get(type_name) {
                    writer.line(format!(
                        "val {} = ConnectionSlots({}, {}, {})",
                        connection_member(type_name, shared),
                        type_reference(type_name),
                        type_reference(&connection.edge),
                        type_reference(&connection.page_info)
                    ));
                }
                if let Some(page_info) = paged.get(type_name) {
                    writer.line(format!(
                        "val {} = PagedSlots({}, {})",
                        paged_member(type_name, shared),
                        type_reference(type_name),
                        type_reference(page_info)
                    ));
                }
            });
        }
    });
    for (name, values) in &shared.enums {
        writer.blank();
        enum_text(&mut writer, name, values);
    }
    for (name, input) in &shared.inputs {
        if input.one_of {
            one_of_input_text(&mut writer, name, &input.fields, converters);
            continue;
        }
        let fields = &input.fields;
        writer.blank();
        let type_name = input_type_name(name);
        writer.line(format!(
            "/** The schema's input object `{name}`. A field left null is absent from the request, as GraphQL distinguishes absent from null. */"
        ));
        let names: Vec<&str> = fields.iter().map(|field| field.name.as_str()).collect();
        let getters = jvm_getters(&names, &["getVariable"]);
        let parameters: Vec<String> = fields
            .iter()
            .zip(getters)
            .map(|(field, getter)| {
                let shape = field_shape(field);
                let default = if shape.non_null { "" } else { " = null" };
                let annotation = getter
                    .map(|getter| format!("@get:JvmName({}) ", string_literal(&getter)))
                    .unwrap_or_default();
                format!(
                    "{annotation}val {}: {}{default}",
                    input_field_name(&field.name),
                    converters.value_type(&shape)
                )
            })
            .collect();
        writer.block(
            format!(
                "data class {type_name}({}) : InputObject",
                parameters.join(", ")
            ),
            |writer| {
                // The pairs are built without a receiver, so a field is read
                // by its own name, whatever it is named.
                let entries: Vec<String> = fields
                    .iter()
                    .map(|field| {
                        let shape = field_shape(field);
                        let read = property_read(&input_field_name(&field.name));
                        let value = if shape.non_null {
                            converters.value_expression(&read, &shape)
                        } else {
                            optional_value_expression(converters, &read, &shape)
                        };
                        format!("{} to {value}", string_literal(&field.name))
                    })
                    .collect();
                writer.line("override val variable: Variable");
                writer.line(format!(
                    "    get() = Variable.Object(Variables.of({}).values)",
                    entries.join(", ")
                ));
            },
        );
    }
    // The objects below declare fields, not getters: two names a getter would
    // spell alike, `Any_true` and `any_true`, keep one each.
    if !shared.guards.is_empty() {
        writer.blank();
        writer.line("/** The conditions `@include` and `@skip` put on selections, which an owner settles once each. */");
        writer.block("object Guards", |writer| {
            for guard in &shared.guards {
                writer.line(format!(
                    "@JvmField val {} = Guard({}, passing = {})",
                    guard_name(&guard.variable, guard.passing),
                    string_literal(&guard.variable),
                    guard.passing
                ));
            }
        });
    }
    if !shared.sites.is_empty() {
        writer.blank();
        writer.line(
            "/** The spreads with `@arguments`, where an owner binds a fragment's scope once. */",
        );
        writer.block("object Sites", |writer| {
            for site in &shared.sites {
                writer.line(format!("@JvmField val {site} = ArgumentSite()"));
            }
        });
    }
    if !shared.abstract_slots.is_empty() {
        writer.blank();
        writer.line("/** Storage keys read on interfaces and unions, each resolved once per concrete type. */");
        writer.block("object AbstractSlots", |writer| {
            for (type_name, slots) in by_type(&shared.abstract_slots) {
                writer.block(format!("object {}", slot_name(type_name)), |writer| {
                    for slot in slots {
                        writer.line(format!(
                            "@JvmField val {} = AbstractSlot({})",
                            slot_member(slot),
                            string_literal(&slot.template)
                        ));
                    }
                });
            }
        });
    }
    // The checks generated for the bases' fragments, which the lenses'
    // printer writes: they are a lens's checks.
    let mut body = writer.finish();
    body.push_str(bases);
    format!("{}{body}", header(package, &body, &[]))
}

/// A slot's declaration in its type's object: a constant key interned, a
/// schema extension's as the client's, or a key with variables to render.
fn slot_declaration(slot: &SlotRef, shared: &Shared) -> String {
    let member = slot_member(slot);
    if slot.has_variables() {
        let arguments: Vec<String> = slot
            .arguments
            .iter()
            .map(|argument| {
                format!(
                    "KeyArgument({}, {})",
                    string_literal(&argument.name),
                    key_parts(&argument.value)
                )
            })
            .collect();
        return format!(
            "val {member} = DynamicKey({}, {}, listOf({}))",
            type_reference(&slot.type_name),
            string_literal(&slot.field),
            arguments.join(", ")
        );
    }
    // A schema extension's slot is the client's: the registry marks it, so
    // a read of it absent reports nothing missing and heals nothing.
    let intern = if shared.client_slots.contains(slot) {
        "clientSlot"
    } else {
        "slot"
    };
    format!(
        "val {member}: Slot = Registry.{intern}({}, {})",
        type_reference(&slot.type_name),
        string_literal(&slot.template)
    )
}

/// A schema enum as a sealed interface: an object per value, keeping the
/// schema's spelling, and `Undeclared` for a value this build does not know.
fn enum_text(writer: &mut Writer, name: &str, values: &[String]) {
    let type_name = enum_type_name(name);
    writer.line(format!(
        "/** The schema's enum `{name}`. A value this build does not know reads as `Undeclared`, with its text. */"
    ));
    writer.block(
        format!("sealed interface {type_name} : GeneratedEnum"),
        |writer| {
            for value in values {
                writer.line(format!(
                    "data object {} : {type_name} {{ override val scalarText: String get() = {} }}",
                    enum_value_name(value, &type_name),
                    string_literal(value)
                ));
            }
            writer.line(format!(
                "data class {UNDECLARED}(override val scalarText: String) : {type_name}"
            ));
            writer.blank();
            writer.block("companion object", |writer| {
                writer.line("/** The value `text` names, or `Undeclared` with it. */");
                writer.block(
                    format!("fun of(text: String): {type_name} = when (text)"),
                    |writer| {
                        for value in values {
                            writer.line(format!(
                                "{} -> {}",
                                string_literal(value),
                                enum_value_name(value, &type_name)
                            ));
                        }
                        writer.line(format!("else -> {UNDECLARED}(text)"));
                    },
                );
            });
        },
    );
}

/// The slots in runs of one type, in the order they come: each run is one
/// nested object.
fn by_type<'a>(slots: impl IntoIterator<Item = &'a SlotRef>) -> Vec<(&'a str, Vec<&'a SlotRef>)> {
    let mut runs: Vec<(&str, Vec<&SlotRef>)> = Vec::new();
    for slot in slots {
        match runs.last_mut() {
            Some((type_name, run)) if *type_name == slot.type_name => run.push(slot),
            _ => runs.push((slot.type_name.as_str(), vec![slot])),
        }
    }
    runs
}

/// What an input object's field holds.
fn field_shape(field: &InputField) -> ValueShape<'_> {
    let base = match field.type_.base_kind() {
        TypeKind::InputObject => Base::Input(field.type_.base_name()),
        _ => Base::Scalar(&field.primitive),
    };
    ValueShape {
        base,
        list: ListShape::of(&field.type_),
        non_null: field.type_.non_null(),
    }
}

/// A `@oneOf` input as a choice: a sealed interface with a data class per
/// field, holding the field's value, non-null, since the one field given is
/// given a value. Each renders the object with its one member.
fn one_of_input_text(
    writer: &mut Writer,
    name: &str,
    fields: &[InputField],
    converters: &Converters,
) {
    writer.blank();
    let type_name = input_type_name(name);
    writer.line(format!(
        "/** The schema's input object `{name}`, of which exactly one field is given: a class per field, with the field's value. */"
    ));
    writer.block(
        format!("sealed interface {type_name} : InputObject"),
        |writer| {
            let shapes: Vec<_> = fields
                .iter()
                .map(|field| {
                    let mut shape = field_shape(field);
                    shape.non_null = true;
                    shape
                })
                .collect();
            // A case is a class nested in the interface, so one named as a
            // type another case's value spells would shadow that type.
            let types: Vec<String> = shapes
                .iter()
                .map(|shape| converters.value_type(shape))
                .collect();
            let joined = types.join(" ");
            let spelled = super::identifiers(&joined);
            // Two fields that capitalize alike, `id` and `Id`, would be one
            // class; the later takes an underscore, as a shadowed name does.
            let mut taken: Vec<String> = Vec::new();
            for (field, shape) in fields.iter().zip(&shapes) {
                let property = input_field_name(&field.name);
                let value = converters.value_expression(&property_read(&property), shape);
                let mut case = one_of_case_name(&field.name, &type_name, &spelled);
                while taken.contains(&case) {
                    case.push('_');
                }
                taken.push(case.clone());
                writer.line(format!(
                    "data class {case}(val {property}: {}) : {type_name} {{ override val variable: Variable get() = Variable.Object(Variables.of({} to {value}).values) }}",
                    converters.value_type(shape),
                    string_literal(&field.name)
                ));
            }
        },
    );
}
