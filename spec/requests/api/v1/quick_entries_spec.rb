# frozen_string_literal: true

require 'swagger_helper'

RSpec.describe 'API V1 Quick entries', type: :request do
  let(:family) do
    Family.create!(
      name: 'API Family',
      currency: 'USD',
      locale: 'en',
      date_format: '%m-%d-%Y'
    )
  end

  let(:user) do
    family.users.create!(
      email: 'api-user@example.com',
      password: 'password123',
      password_confirmation: 'password123'
    )
  end

  let(:api_key) do
    key = ApiKey.generate_secure_key
    ApiKey.create!(
      user: user,
      name: 'API Docs Key',
      key: key,
      scopes: %w[read_write],
      source: 'web'
    )
  end

  let(:'X-Api-Key') { api_key.plain_key }

  let!(:account) do
    family.accounts.create!(
      name: 'Family wallet',
      balance: 1000,
      currency: 'USD',
      owner: user,
      accountable: Depository.new
    ).tap { |account| user.update!(default_account: account) }
  end

  path '/api/v1/quick_entries' do
    post 'Record an expense from a phone automation' do
      tags 'Quick entries'
      description 'Records an expense in the default account of the API key owner, dated today in the family ' \
                  'time zone. `message` is a ready notification text on success and on failure.'
      security [ { apiKeyAuth: [] } ]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        properties: {
          amount: {
            type: :string,
            description: 'The amount as displayed, with its currency symbol or code (the family currency when ' \
                         'absent). Required unless `text` is sent.',
            example: '$12.50'
          },
          merchant: {
            type: :string,
            description: "Becomes the transaction's name and its merchant, which is created when the family has none of that name.",
            example: 'Corner Cafe'
          },
          text: {
            type: :string,
            description: 'Both in one field, for what `amount` and `merchant` leave blank. First line: the ' \
                         'amount. Following lines: the merchant.',
            example: "$12.50\nCorner Cafe"
          },
          notes: { type: :string, description: 'Notes to store with the transaction' }
        }
      }

      response '201', 'expense recorded' do
        schema type: :object,
               required: %w[id message name amount currency date account],
               properties: {
                 id: { type: :string, format: :uuid, description: 'Transaction ID' },
                 message: { type: :string },
                 name: { type: :string },
                 amount: { type: :string },
                 currency: { type: :string },
                 date: { type: :string, format: :date },
                 account: {
                   type: :object,
                   required: %w[id name],
                   properties: {
                     id: { type: :string, format: :uuid },
                     name: { type: :string }
                   }
                 }
               }

        let(:body) { { amount: '$12.50', merchant: 'Corner Cafe', notes: 'Apple Pay' } }

        run_test!
      end

      response '422', 'unreadable amount, zero amount or no default account' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:body) { { amount: 'abc', merchant: 'Corner Cafe' } }

        run_test!
      end
    end
  end
end
