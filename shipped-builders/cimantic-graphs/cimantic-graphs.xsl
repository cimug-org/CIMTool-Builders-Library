<?xml version="1.0" encoding="UTF-8"?>
<!--
This builder is released under a BSD-3 license as part of the CIMantic Graphs library developed by PNNL.

This software was created under a project sponsored by the U.S. Department of Energy's Office of Electricity,
an agency of the United States Government. Neither the United States Government nor the United States Department
of Energy, nor Battelle, nor any of their employees, nor any jurisdiction or organization that has cooperated
in the development of these materials, makes any warranty, express or implied, or assumes any legal liability
or responsibility for the accuracy, completeness, or usefulness or any information, apparatus, product, software,
or process disclosed, or represents that its use would not infringe privately owned rights.

Reference herein to any specific commercial product, process, or service by trade name, trademark, manufacturer,
or otherwise does not necessarily constitute or imply its endorsement, recommendation, or favoring by the United
States Government or any agency thereof, or Battelle Memorial Institute. The views and opinions of authors expressed
herein do not necessarily state or reflect those of the United States Government or any agency thereof.

PACIFIC NORTHWEST NATIONAL LABORATORY operated by BATTELLE for the UNITED STATES DEPARTMENT OF ENERGY
under Contract DE-AC05-76RL01830
-->
<xsl:stylesheet version="3.0"
                xmlns:xsl="http://www.w3.org/1999/XSL/Transform"
                xmlns:xs="http://www.w3.org/2001/XMLSchema"
                xmlns:a="http://langdale.com.au/2005/Message#"
                xmlns:sawsdl="http://www.w3.org/ns/sawsdl"
                xmlns:fn="http://www.w3.org/2005/xpath-functions"
                xmlns:map="http://www.w3.org/2005/xpath-functions/map"
                xmlns:local="urn:local-functions"
                xmlns="http://langdale.com.au/2009/Indent"
                exclude-result-prefixes="xs fn map local">

    <xsl:output indent="yes" method="xml" encoding="utf-8"/>

    <!-- Parameters with default values -->
    <xsl:param name="version" as="xs:string?" select="()"/>
    <xsl:param name="baseURI" as="xs:string" required="yes"/>
    <xsl:param name="ontologyURI" as="xs:string" required="yes"/>
    <xsl:param name="envelope" as="xs:string" select="'Profile'"/>
    <xsl:param name="package" as="xs:string" select="'au.com.langdale.cimtool.generated'"/>

    <!-- Key for tracing parent-child inheritance. A class with several supertypes is left
         out: it is generated after the whole hierarchy (see a:Catalog). -->
    <xsl:key name="classes_by_super" match="a:Root[count(a:SuperType) eq 1] | a:ComplexType[count(a:SuperType) eq 1]" use="a:SuperType/@name"/>

    <xsl:key name="inverse_references" match="a:InverseReference | a:InverseInstance" use="substring-after(@basePropertyClass, '#')"/>

    <xsl:variable name="python_keywords" as="xs:string*" select="(
            'and', 'as', 'assert', 'break', 'class', 'continue', 'def', 'del',
            'elif', 'else', 'except', 'finally', 'for', 'from', 'global', 'if',
            'import', 'in', 'is', 'lambda', 'nonlocal', 'not', 'or', 'pass',
            'raise', 'return', 'try', 'while', 'with', 'yield'
        )"/>

    <!-- XML prefix for each namespace a profile may use (CIMTool passes builders no
         prefixes; same approach as the shipped linkml.xsl). The profile's own ontology
         is always 'cim'. Add an entry here when a profile uses a new extension namespace:
         generation stops on any used namespace that has no prefix. -->
    <xsl:variable name="cim_namespace" as="xs:string" select="concat($ontologyURI, '#')"/>
    <xsl:variable name="prefixes" as="map(xs:string, xs:string)" select="map:merge((
            map {$cim_namespace: 'cim'},
            map {
                'http://iec.ch/TC57/CIM100-European#': 'eu',
                'http://entsoe.eu/CIM/SchemaExtension/3/1#': 'entsoe',
                'http://entsoe.eu/ns/nc#': 'nc',
                'http://GB/placeholder/ext#': 'gb',
                'http://gridappsd.org/CIM/extension#': 'gad',
                'http://epri.com/gmdm/2025#': 'gmdm',
                'http://purl.org/dc/elements/1.1/': 'dc',
                'http://www.w3.org/ns/dcat#': 'dcat',
                'http://purl.org/dc/terms/': 'dcterms',
                'http://www.w3.org/ns/prov#': 'prov',
                'https://cim4.eu/ns/Metadata-European#': 'eumd',
                'http://iec.ch/TC57/61970-552/DifferenceModel/1#': 'dm',
                'http://iec.ch/TC57/61970-552/ModelDescription/1#': 'md',
                'http://www.w3.org/ns/adms#': 'adms',
                'http://iec.ch/TC57/ns/CIM/prof-cim#': 'profcim',
                'http://www.w3.org/ns/dx/prof/#': 'prof',
                'http://www.w3.org/2002/07/owl#': 'owl'
            }), map {'duplicates': 'use-first'})"/>

    <!-- Namespaces of every class and property in this profile, the ontology first -->
    <xsl:variable name="used_namespaces" as="xs:string*" select="distinct-values((
            $cim_namespace,
            //(@baseClass | @baseProperty)[matches(., '[#/]')] ! local:namespace(.)))"/>

    <!-- Template for top-level item in schema file -->
    <xsl:template match="a:Catalog">
        <document>
            <!-- Header imports -->
            <xsl:call-template name="generate_imports"/>

            <!-- Documentation -->
            <xsl:call-template name="generate_documentation"/>

            <!-- Generate CIMStereotype enum -->
            <xsl:call-template name="generate_cim_stereotype_enum"/>

            <!-- Constants -->
            <item>BASE_URI = '<xsl:value-of select="$baseURI"/>'</item>
            <item>ONTOLOGY_URI = '<xsl:value-of select="$ontologyURI"/>#'</item>
            <xsl:call-template name="generate_namespaces"/>
            <item/>

            <!-- Process classes hierarchically, a profile's own Identity first: every other
                 root class then inherits from it -->
            <xsl:apply-templates select="(a:Root | a:ComplexType)[not(a:SuperType)][@name = 'Identity']" mode="super"/>
            <xsl:apply-templates select="(a:Root | a:ComplexType)[not(a:SuperType)][@name != 'Identity']" mode="super"/>

            <!-- Then classes with several supertypes (Dataset(Model, Resource)) and their
                 subclasses, once all their supertypes are defined -->
            <xsl:apply-templates select="(a:Root | a:ComplexType)[count(a:SuperType) gt 1]" mode="lower"/>

            <!-- Process enumerations, excluding UnitSymbol and UnitMultiplier: they are
                 imported from cimprofiles.units, and redefining them would shadow the
                 enums the CIMUnit classes use -->
            <xsl:apply-templates select="a:EnumeratedType[not(@name = 'UnitSymbol' or @name = 'UnitMultiplier')]" mode="enumeration"/>

            <!-- Process primitives -->
            <xsl:apply-templates select="a:SimpleType" mode="units"/>

            <!-- Process compounds -->
            <xsl:apply-templates select="a:CompoundType" mode="super"/>
        </document>
    </xsl:template>

    <!-- Generate imports section -->
    <xsl:template name="generate_imports">
        <item>from __future__ import annotations</item>
        <item>import logging</item>
        <item>from dataclasses import dataclass, field</item>
        <item>from enum import Enum</item>
        <item>from typing import Optional</item>
        <xsl:if test="(a:Root | a:ComplexType)[@name = 'Identity']">
            <item>from uuid import UUID</item>
        </xsl:if>
        <item>from cimprofiles.identity import Identity, stereotype</item>
        <item>from cimprofiles.units import CIMUnit, UnitSymbol, UnitMultiplier</item>
        <item>_log = logging.getLogger(__name__)</item>
    </xsl:template>

    <!-- NAMESPACES = {prefix: uri} for every namespace the profile uses, 'cim' first.
         Serializers read the XML prefixes from here. -->
    <xsl:template name="generate_namespaces">
        <xsl:for-each select="$used_namespaces[not(map:contains($prefixes, .))]">
            <xsl:message terminate="yes">cimantic-graphs: namespace <xsl:value-of select="."/> has no XML prefix; add it to $prefixes in cimantic-graphs.xsl</xsl:message>
        </xsl:for-each>
        <xsl:variable name="entries" as="xs:string*">
            <xsl:for-each select="$used_namespaces">
                <xsl:sort select="if (. eq $cim_namespace) then '' else $prefixes(.)"/>
                <xsl:sequence select="concat('''', $prefixes(.), ''': ''', ., '''')"/>
            </xsl:for-each>
        </xsl:variable>
        <item>NAMESPACES = {<xsl:value-of select="string-join($entries, ', ')"/>}</item>
    </xsl:template>

    <!-- Generate documentation section -->
    <xsl:template name="generate_documentation">
        <list begin="'''" indent="" end="'''">
            <item>Annotated CIMantic Graphs data profile for <xsl:value-of select="$envelope"/></item>
            <item>Generated by CIMTool http://cimtool.org</item>
        </list>
        <item/>
    </xsl:template>

    <!-- Template for top-level classes with no inheritance: subclasses of the core Identity
         of cimprofiles.identity. A profile's own Identity class (CIM18) is one too,
         class Identity(Identity), which the rest of the module then inherits from: it adds
         the profile's metadata, such as the namespace, to the core identifier field. -->
    <xsl:template match="a:Root | a:ComplexType | a:CompoundType" mode="super">
        <xsl:call-template name="generate_stereotype"/>

        <xsl:variable name="class_name" select="local:sanitize_name(@name, @name)"/>

        <item>@dataclass(repr=False, eq=False)</item>
        <item>class <xsl:value-of select="$class_name"/>(Identity):</item>

        <xsl:call-template name="generate_class_docstring"/>

        <!-- Process attributes -->
        <xsl:apply-templates select="a:Simple" mode="simple_attribute"/>
        <xsl:apply-templates select="a:Domain | a:Enumerated" mode="attribute"/>
        <!-- Process inverse references first (they come from other classes).
             When a profile selects both ends of an association, the same field is
             also emitted below as this class's own reference (serialize=True).
             Python keeps the last definition, so the own reference must come last. -->
        <xsl:apply-templates select="key('inverse_references', @name)" mode="inverse_association"/>
        <xsl:apply-templates select="a:Instance | a:Reference | a:Compound" mode="association"/>

        <!-- Add class metadata -->
        <xsl:call-template name="generate-class-metadata"/>

        <!-- Process child classes -->
        <xsl:apply-templates select="key('classes_by_super', @name)" mode="lower"/>
    </xsl:template>

    <!-- Template for lower level classes: one base per supertype, in profile order
         (class Dataset(Model, Resource)) -->
    <xsl:template match="a:Root | a:ComplexType" mode="lower">
        <xsl:call-template name="generate_stereotype"/>

        <item>@dataclass(repr=False, eq=False)</item>

        <xsl:variable name="class_name" select="local:sanitize_name(@name, @name)"/>
        <item>class <xsl:value-of select="$class_name"/>(<xsl:value-of select="string-join(a:SuperType/@name, ', ')"/>):</item>

        <xsl:call-template name="generate_class_docstring"/>

        <!-- Process attributes -->
        <xsl:apply-templates select="a:Simple" mode="simple_attribute"/>
        <xsl:apply-templates select="a:Domain | a:Enumerated" mode="attribute"/>
        <!-- Process inverse references first (they come from other classes).
             When a profile selects both ends of an association, the same field is
             also emitted below as this class's own reference (serialize=True).
             Python keeps the last definition, so the own reference must come last. -->
        <xsl:apply-templates select="key('inverse_references', @name)" mode="inverse_association"/>
        <xsl:apply-templates select="a:Instance | a:Reference | a:Compound" mode="association"/>

        <!-- Add class metadata -->
        <xsl:call-template name="generate-class-metadata"/>

        <!-- Process child classes -->
        <xsl:apply-templates select="key('classes_by_super', @name)" mode="lower"/>
    </xsl:template>

    <!-- Generate stereotype decorator -->
    <xsl:template name="generate_stereotype">
        <!-- Parse Stereotype -->
        <xsl:for-each select="a:Stereotype">
            <item>@stereotype(CIMStereotype.<xsl:value-of select="local:sanitize_name(@label, @label)"/>)</item>
        </xsl:for-each>
    </xsl:template>

    <!-- Generate class docstring -->
    <xsl:template name="generate_class_docstring">
        <list begin="    '''" indent="    " end="    '''">
            <xsl:for-each select="a:Comment">
                <wrap width="70">
                    <xsl:value-of select="."/>
                </wrap>
            </xsl:for-each>
        </list>
        <item/>
    </xsl:template>

    <!-- Generate class docstring -->
    <xsl:template name="generate_attr_docstring">
        <list begin="'''" indent="" end="'''">
            <xsl:for-each select="a:Comment">
                <wrap width="66">
                    <xsl:value-of select="."/>
                </wrap>
            </xsl:for-each>
        </list>
        <item/>
    </xsl:template>

    <!-- Template for processing inverse references -->
    <xsl:template match="a:InverseReference | a:InverseInstance" mode="inverse_association">
        <xsl:variable name="field_name" select="local:sanitize_name(@name, (@type, 'unknown')[1])"/>
        <xsl:variable name="target_type" select="@type"/>
        <xsl:variable name="inverse_property" select="substring-after(@inverseBaseProperty, '#')"/>

        <list begin="" indent="    " end="">
            <xsl:choose>
                <xsl:when test="(@maxOccurs castable as xs:integer and xs:integer(@maxOccurs) le 1) or @maxOccurs = '1' or @maxOccurs = '0'">
                    <item>
                        <xsl:value-of select="$field_name"/>: Optional[<xsl:value-of select="$target_type"/>] = field(
                    </item>
                    <list begin="" indent="    " end="">
                        <item>default=None,</item>
                    </list>
                </xsl:when>
                <xsl:otherwise>
                    <item>
                        <xsl:value-of select="$field_name"/>: list[<xsl:value-of select="$target_type"/>] = field(
                    </item>
                    <list begin="" indent="    " end="">
                        <item>default_factory=list,</item>
                    </list>
                </xsl:otherwise>
            </xsl:choose>

            <list begin="" indent="    " end="">
                <item>metadata={</item>
                <xsl:call-template name="generate_inverse_association_metadata"/>
                <item>})</item>
            </list>

            <xsl:call-template name="generate_attr_docstring"/>
        </list>
    </xsl:template>

    <!-- Template for Domain attributes with datatypes -->
    <xsl:template match="a:Domain | a:Enumerated" mode="attribute">
        <xsl:if test="(@maxOccurs castable as xs:integer and xs:integer(@maxOccurs) le 1) or @maxOccurs = '1' or @maxOccurs = '0'">
            <xsl:variable name="python_type" select="local:get_python_type(@xstype)"/>
            <xsl:variable name="field_name" select="local:sanitize_name(@name, (@type, 'unknown')[1])"/>

            <list begin="" indent="    " end="">
                <item>
                    <xsl:value-of select="$field_name"/>: Optional[
                    <xsl:choose>
                        <xsl:when test="$python_type = 'str'">
                            <xsl:value-of select="(@type, 'str')[1]"/>
                        </xsl:when>
                        <xsl:otherwise>
                            <xsl:value-of select="(@type, 'str')[1]"/>
                            <!-- <xsl:value-of select="$python_type"/> | <xsl:value-of select="(@type, 'str')[1]"/> -->
                        </xsl:otherwise>
                    </xsl:choose>
                    ] = field(
                </item>

                <list begin="" indent="    " end="">
                    <item>default=None,</item>
                    <item>metadata={</item>
                    <xsl:call-template name="generate_attribute_metadata"/>
                    <item>})</item>
                </list>

                <xsl:call-template name="generate_attr_docstring"/>
            </list>
        </xsl:if>
    </xsl:template>

    <!-- Template for Simple attributes with primitive datatypes -->
    <xsl:template match="a:Simple" mode="simple_attribute">
        <xsl:if test="(@maxOccurs castable as xs:integer and xs:integer(@maxOccurs) le 1) or @maxOccurs = '1' or @maxOccurs = '0'">
            <!-- Identity.identifier keeps the UUID type of the core field it redefines, which
                 the core Identity.__post_init__ relies on -->
            <xsl:variable name="python_type" select="
                if (@baseProperty = concat($cim_namespace, 'Identity.identifier')) then 'UUID'
                else local:get_python_type(@xstype)"/>
            <xsl:variable name="field_name" select="local:sanitize_name(@name, (@xstype, 'unknown')[1])"/>

            <list begin="" indent="    " end="">
                <item>
                    <xsl:value-of select="$field_name"/>: Optional[<xsl:value-of select="$python_type"/>] = field(
                </item>

                <list begin="" indent="    " end="">
                    <item>default=None,</item>
                    <item>metadata={</item>
                    <xsl:call-template name="generate_attribute_metadata"/>
                    <item>})</item>
                </list>

                <xsl:call-template name="generate_attr_docstring"/>
            </list>
        </xsl:if>
    </xsl:template>

    <!-- Template for associations with other classes -->
    <xsl:template match="a:Instance | a:Reference | a:Compound" mode="association">
        <xsl:variable name="field_name" select="local:sanitize_name(@name, (@type, 'unknown')[1])"/>

        <list begin="" indent="    " end="">
            <xsl:choose>
                <xsl:when test="(@maxOccurs castable as xs:integer and xs:integer(@maxOccurs) le 1) or @maxOccurs = '1' or @maxOccurs = '0'">
                    <item>
                        <xsl:value-of select="$field_name"/>: Optional[<xsl:value-of select="(@type, 'object')[1]"/>] = field(
                    </item>
                    <list begin="" indent="    " end="">
                        <item>default=None,</item>
                    </list>
                </xsl:when>
                <xsl:otherwise>
                    <item>
                        <xsl:value-of select="$field_name"/>: list[<xsl:value-of select="(@type, 'object')[1]"/>] = field(
                    </item>
                    <list begin="" indent="    " end="">
                        <item>default_factory=list,</item>
                    </list>
                </xsl:otherwise>
            </xsl:choose>

            <list begin="" indent="    " end="">
                <item>metadata={</item>
                <xsl:call-template name="generate-association-metadata"/>
                <item>})</item>
            </list>

            <xsl:call-template name="generate_attr_docstring"/>
        </list>
    </xsl:template>

    <!-- Template for enumerations -->
    <xsl:template match="a:EnumeratedType" mode="enumeration">
        <xsl:variable name="enum-name" select="local:sanitize_name(@name, @name)"/>

        <xsl:call-template name="generate_stereotype"/>
        <item>class <xsl:value-of select="$enum-name"/>(Enum):</item>

        <xsl:call-template name="generate_class_docstring"/>

        <xsl:for-each select="a:EnumeratedValue">
            <xsl:variable name="value-name" select="local:sanitize_name(@name, @name)"/>
            <list begin="" indent="    " end="">
                <item><xsl:value-of select="$value-name"/> = '<xsl:value-of select="$value-name"/>'</item>
                <xsl:call-template name="generate_attr_docstring"/>
            </list>
        </xsl:for-each>

        <!-- Add class metadata -->
        <xsl:call-template name="generate-class-metadata"/>

    </xsl:template>

    <!-- Template for CIM Units as SimpleType -->
    <xsl:template match="a:SimpleType" mode="units">
        <xsl:call-template name="generate_stereotype"/>
        <item>@dataclass(repr=False, eq=False)</item>
        <item>class <xsl:value-of select="@name"/>(CIMUnit):</item>

        <xsl:call-template name="generate_class_docstring"/>

        <!-- Process Simple elements -->
        <xsl:for-each select="a:Simple">
            <xsl:variable name="python_type" select="local:get_python_type(@xstype)"/>
            <list begin="" indent="    " end="">
                <item><xsl:value-of select="@name"/>: <xsl:value-of select="$python_type"/> = field()</item>
            </list>
        </xsl:for-each>

        <!-- Process multiplier fields -->
        <xsl:for-each select="a:Enumerated[@name='multiplier']">
            <xsl:variable name="multiplier-const" select="if (@constant = '' or @constant = 'none') then 'none' else @constant"/>
            <list begin="" indent="    " end="">
                <item><xsl:value-of select="@name"/>: <xsl:value-of select="@type"/> = field(default=<xsl:value-of select="@type"/>.<xsl:value-of select="$multiplier-const"/>)</item>
            </list>
        </xsl:for-each>

        <!-- Process unit fields as properties -->
        <xsl:for-each select="a:Enumerated[@name='unit']">
            <xsl:variable name="unit-const" select="if (@constant = '' or @constant = 'none') then 'none' else @constant"/>
            <list begin="" indent="    " end="">
                <item>@property  # read-only</item>
                <item>def <xsl:value-of select="@name"/>(self):</item>
                <list begin="" indent="    " end="">
                    <item>return <xsl:value-of select="@type"/>.<xsl:value-of select="$unit-const"/></item>
                </list>
            </list>
        </xsl:for-each>

        <!-- Add __init__ method -->
        <xsl:variable name="unit-const" select="if (a:Enumerated[@name='unit']/@constant = '' or a:Enumerated[@name='unit']/@constant = 'none') then 'none' else a:Enumerated[@name='unit']/@constant"/>
        <list begin="" indent="    " end="">
            <item>def __init__(self, value, input_unit: str='<xsl:value-of select="$unit-const"/>', input_multiplier: Optional[str]=None):</item>
            <list begin="" indent="    " end="">
                <item>self.__pint__(value=value, input_unit=input_unit, input_multiplier=input_multiplier)</item>
            </list>
        </list>

        <!-- Add class metadata -->
        <xsl:call-template name="generate-class-metadata"/>
        <item/>
    </xsl:template>

    <!-- Build a Python list literal of stereotype labels for the current element -->
    <xsl:template name="generate_stereotype_list">
        <xsl:text>[</xsl:text>
        <xsl:for-each select="a:Stereotype">
            <xsl:if test="position() &gt; 1">, </xsl:if>
            <xsl:text>'</xsl:text><xsl:value-of select="@label"/><xsl:text>'</xsl:text>
        </xsl:for-each>
        <xsl:text>]</xsl:text>
    </xsl:template>

    <!-- Generate attribute metadata -->
    <xsl:template name="generate_attribute_metadata">
        <item>'type': 'Attribute',</item>
        <item>'stereotypes': <xsl:call-template name="generate_stereotype_list"/>,</item>
        <item>'minOccurs': '<xsl:value-of select="(@minOccurs, '0')[1]"/>',</item>
        <item>'maxOccurs': '<xsl:value-of select="(@maxOccurs, '1')[1]"/>',</item>
        <item>'namespace': '<xsl:value-of select="local:namespace((@baseProperty, '#')[1])"/>',</item>
        <item>'serialize': True,</item>
        <!-- Uncomment lines below to include docstring in attribute metadata (for AI training, etc.)-->
        <!-- <item> 'docstring': </item> -->
        <!-- <xsl:call-template name="generate_class_docstring"/> -->
    </xsl:template>

    <!-- Generate association metadata -->
    <xsl:template name="generate-association-metadata">
        <item>'type': 'Association',</item>
        <item>'stereotypes': <xsl:call-template name="generate_stereotype_list"/>,</item>
        <item>'minOccurs': '<xsl:value-of select="(@minOccurs, '0')[1]"/>',</item>
        <item>'maxOccurs': '<xsl:value-of select="(@maxOccurs, '1')[1]"/>',</item>
        <item>'inverse': '<xsl:value-of select="substring-after((@inverseBaseProperty, '#')[1],'#')"/>',</item>
        <item>'namespace': '<xsl:value-of select="local:namespace((@baseProperty, '#')[1])"/>',</item>
        <item>'serialize': True,</item>
        <!-- Uncomment lines below to include docstring in attribute metadata (for AI training, etc.)-->
        <!-- <item> 'docstring': </item> -->
        <!-- <xsl:call-template name="generate_class_docstring"/> -->
    </xsl:template>

    <!-- Generate inverse association metadata -->
    <xsl:template name="generate_inverse_association_metadata">
        <item>'type': 'Association',</item>
        <item>'stereotypes': <xsl:call-template name="generate_stereotype_list"/>,</item>
        <item>'minOccurs': '<xsl:value-of select="(@minOccurs, '0')[1]"/>',</item>
        <item>'maxOccurs': '<xsl:value-of select="(@maxOccurs, '1')[1]"/>',</item>
        <item>'inverse': '<xsl:value-of select="substring-after(@inverseBaseProperty, '#')"/>',</item>
        <item>'namespace': '<xsl:value-of select="local:namespace((@baseProperty, '#')[1])"/>',</item>
        <item>'serialize': False,</item>
        <!-- Uncomment lines below to include docstring in attribute metadata (for AI training, etc.)-->
        <!-- <item> 'docstring': </item> -->
        <!-- <xsl:call-template name="generate_class_docstring"/> -->
    </xsl:template>

    <!-- Generate class metadata attributes -->
    <xsl:template name="generate-class-metadata">
        <xsl:variable name="namespace" select="local:namespace((@baseClass, '#')[1])"/>
        <xsl:variable name="package" select="@package"/>
        <xsl:variable name="minOccurs" select="(@minOccurs, '0')[1]"/>
        <xsl:variable name="maxOccurs" select="(@maxOccurs, '1')[1]"/>

        <list begin="" indent="    " end="">
            <item>@property</item>
            <item>def __namespace__(self):</item>
            <list begin="" indent="    " end="">
                <item>return '<xsl:value-of select="$namespace"/>'</item>
            </list>
            <item>@property</item>
            <item>def __package__(self):</item>
            <list begin="" indent="    " end="">
                <item>return '<xsl:value-of select="$package"/>'</item>
            </list>
            <item>@property</item>
            <item>def __minOccurs__(self):</item>
            <list begin="" indent="    " end="">
                <item>return '<xsl:value-of select="$minOccurs"/>'</item>
            </list>
            <item>@property</item>
            <item>def __maxOccurs__(self):</item>
            <list begin="" indent="    " end="">
                <item>return '<xsl:value-of select="$maxOccurs"/>'</item>
            </list>
            <item/>
        </list>
    </xsl:template>

    <!-- Namespace of a class or property IRI: everything up to its last '#' or '/'.
         CIM namespaces end in '#', Dublin Core ones (http://purl.org/dc/terms/) in '/'. -->
    <xsl:function name="local:namespace" as="xs:string">
        <xsl:param name="iri" as="xs:string"/>
        <xsl:sequence select="replace($iri, '^(.*[#/]).*$', '$1')"/>
    </xsl:function>

    <!-- Function to get Python type mapping using explicit choose/when -->
    <xsl:function name="local:get_python_type" as="xs:string">
        <xsl:param name="xstype" as="xs:string?"/>
        <xsl:choose>
            <xsl:when test="not($xstype) or string-length($xstype) = 0">str</xsl:when>
            <xsl:when test="$xstype = 'string' or $xstype = 'String'">str</xsl:when>
            <xsl:when test="$xstype = 'integer' or $xstype = 'Integer' or $xstype = 'int'">int</xsl:when>
            <xsl:when test="$xstype = 'float' or $xstype = 'Float'">float</xsl:when>
            <xsl:when test="$xstype = 'double' or $xstype = 'Double'">float</xsl:when>
            <xsl:when test="$xstype = 'boolean' or $xstype = 'Boolean'">bool</xsl:when>
            <xsl:otherwise>str</xsl:otherwise>
        </xsl:choose>
    </xsl:function>

    <!-- Function to sanitize names with proper null handling -->
    <xsl:function name="local:sanitize_name" as="xs:string">
        <xsl:param name="name" as="xs:string"/>
        <xsl:param name="type" as="xs:string"/>

        <!-- Handle EAID_ prefixed names -->
        <xsl:variable name="clean_name" select="
            if (contains($name, 'EAID_')) then $type
            else replace($name, '[^a-zA-Z0-9_]', '')"/>

        <!-- Remove all whitespace characters (spaces, tabs, newlines, etc.) -->
        <xsl:variable name="no_whitespace" select="replace($clean_name, '\s+', '')"/>

        <!-- Handle empty names -->
        <xsl:variable name="safe_name" select="
            if (string-length($no_whitespace) = 0) then 'unnamed'
            else $no_whitespace"/>

        <!-- Handle names starting with digits -->
        <xsl:variable name="prefixed_name" select="
            if (matches($safe_name, '^[0-9]')) then concat('_', $safe_name)
            else $safe_name"/>

        <!-- Handle Python keywords -->
        <xsl:sequence select="
            if ($prefixed_name = $python_keywords) then concat('_', $prefixed_name)
            else $prefixed_name"/>
    </xsl:function>

    <!-- Template to generate CIMStereotype enum from all stereotypes in the document -->
    <xsl:template name="generate_cim_stereotype_enum">

        <xsl:variable name="all_stereotypes" as="xs:string*">
            <xsl:for-each-group select="//a:Stereotype[local:sanitize_name(@label, @label)]" group-by="@label">
                <xsl:sort select="local:sanitize_name(@label, @label)"/>
                <xsl:sequence select="local:sanitize_name(@label, @label)"/>
            </xsl:for-each-group>
        </xsl:variable>

        <xsl:if test="exists($all_stereotypes)">
            <item>class CIMStereotype(Enum):</item>
            <list begin="" indent="    " end="">
                <xsl:for-each select="$all_stereotypes">
                    <item><xsl:value-of select="."/> = "<xsl:value-of select="."/>"</item>
                </xsl:for-each>
            </list>
            <item/>
        </xsl:if>
    </xsl:template>

</xsl:stylesheet>
