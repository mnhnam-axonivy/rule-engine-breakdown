import type { ConfigurationData, Script, VariableInfo } from '@axonivy/process-editor-inscription-protocol';
import { IVY_SCRIPT_TYPES } from '@axonivy/process-editor-inscription-protocol';
import { useMemo } from 'react';
import { BrowserReplacesValue } from '../../../widgets/code-editor/useCodeEditor';
import { MappingField } from '../../common/mapping-tree/MappingPart';
import { useConfigurationData } from './useConfigurationData';

type Row = { attribute: string; widget: Script };

// the table keys a value by the name of its row: a label that is taken already gets a number
const mappingRows = (widgets: Script[]): Row[] => {
  const takenAttributes = new Set<string>();
  return widgets.map(widget => {
    let attribute = widget.label;
    for (let number = 2; takenAttributes.has(attribute); number++) {
      attribute = `${widget.label} (${number})`;
    }
    takenAttributes.add(attribute);
    return { attribute, widget };
  });
};

const rowsVariableInfo = (rows: Row[]): VariableInfo => ({
  variables: rows.map(({ attribute, widget }) => {
    const type = widget.requiredType || IVY_SCRIPT_TYPES.STRING;
    return { attribute, type, simpleType: type, description: widget.help };
  }),
  types: {}
});

const rowValues = (rows: Row[], userConfig: ConfigurationData['userConfig']) =>
  Object.fromEntries(
    rows.flatMap(({ attribute, widget }) => {
      const value = userConfig[widget.configKey];
      return value ? [[attribute, value]] : [];
    })
  );

/** The mapping fields of the shown value as a mapping table: a row per field, named by its label, its help as tooltip. */
export const FieldMapping = ({ widgets }: { widgets: Script[] }) => {
  const { config, updateUserConfig } = useConfigurationData();
  const rows = useMemo(() => mappingRows(widgets), [widgets]);
  const variableInfo = useMemo(() => rowsVariableInfo(rows), [rows]);
  const onChange = (change: Record<string, string>) =>
    rows.forEach(({ attribute, widget }) => {
      const value = change[attribute] ?? '';
      if (value !== (config.userConfig[widget.configKey] ?? '')) {
        updateUserConfig(widget.configKey, value);
      }
    });
  return (
    <BrowserReplacesValue value={true}>
      <MappingField
        path='userConfig'
        data={rowValues(rows, config.userConfig)}
        variableInfo={variableInfo}
        onChange={onChange}
        browsers={['attr', 'func', 'type', 'cms']}
      />
    </BrowserReplacesValue>
  );
};
