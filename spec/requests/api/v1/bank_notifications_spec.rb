# frozen_string_literal: true

require 'swagger_helper'

RSpec.describe 'API V1 Bank notifications', type: :request do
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

  path '/api/v1/bank_notifications' do
    post 'Record the payment a bank notification tells of' do
      tags 'Bank notifications'
      description 'Takes the notification of a banking app as the phone received it and records the card payment ' \
                  'in the default account of the API key owner. A payment already recorded by a quick entry, a bill ' \
                  'or by hand is not recorded again. Adverts and unknown texts are ignored.'
      security [ { apiKeyAuth: [] } ]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        properties: {
          app: { type: :string, description: 'The name of the app. Revolut and Millennium are known.', example: 'Millennium' },
          title: { type: :string, example: 'Bank Millennium' },
          body: {
            type: :string,
            example: 'Debit card payment: Amount: -12.50 PLN, Card: Visa **** 1111, Date:18/11/2026 14:30'
          },
          date: {
            type: :string,
            description: 'When the notification came, ISO 8601 with seconds. Lets the same notification be sent ' \
                         'twice without a second transaction. Now, when absent.',
            example: '2026-11-18T14:30:05+01:00'
          }
        }
      }

      result = {
        type: :object,
        required: %w[status message transaction_id],
        properties: {
          status: { type: :string, enum: %w[recorded known blik ignored] },
          message: { type: :string, nullable: true, description: 'A notification text, null when there is nothing to say' },
          transaction_id: { type: :string, format: :uuid, nullable: true }
        }
      }

      response '201', 'payment recorded' do
        schema result

        let(:body) { { app: 'Millennium', title: 'Bank Millennium', body: 'Debit card payment: Amount: -12.50 PLN, Card: Visa **** 1111, Date:18/11/2026 14:30' } }

        run_test!
      end

      response '200', 'nothing recorded: known already, or not a payment' do
        schema result

        let(:body) { { app: 'Millennium', title: 'Bank Millennium', body: 'Make the app your own!' } }

        run_test!
      end

      response '422', 'unreadable amount, zero amount or no default account' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:body) { { app: 'Revolut', title: 'Corner Cafe', body: 'Оплата: abc' } }

        run_test!
      end
    end
  end
end
