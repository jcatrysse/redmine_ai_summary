require_relative '../rails_helper'

RSpec.describe AiSummaryProjectSetting, type: :model do
  fixtures :projects

  let(:project) { projects(:projects_001) }

  it 'is valid with blank model parameters JSON' do
    setting = described_class.new(project: project, model_parameters_json: '')
    expect(setting).to be_valid
  end

  it 'is invalid with malformed JSON' do
    setting = described_class.new(project: project, model_parameters_json: '{bad json')
    expect(setting).not_to be_valid
    expect(setting.errors[:model_parameters_json]).to be_present
  end

  it 'names the wrong fields in the language of the user' do
    setting = described_class.new(project: project, model_parameters_json: '[]', max_completion_tokens: -1, subtask_summary_max_depth: -1)
    messages = I18n.with_locale(:nl) { setting.tap(&:valid?).errors.full_messages }
    expect(messages).to contain_exactly(start_with('Modelparameters (JSON) '), start_with('Max. voltooiingstokens '), start_with('Maximale subtaakdiepte '))
  end

  it 'is invalid when JSON is not an object' do
    setting = described_class.new(project: project, model_parameters_json: '[]')
    expect(setting).not_to be_valid
    expect(setting.errors[:model_parameters_json]).to be_present
  end
end
