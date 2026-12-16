DiscourseFcmNotifications::Engine.routes.draw do
  get '/automatic_subscribe' => 'push#automatic_subscribe'
  post '/subscribe' => 'push#subscribe'
  post '/unsubscribe' => 'push#unsubscribe'
  post '/devices' => 'push#register_device'
  delete '/devices' => 'push#unregister_device'
end

Discourse::Application.routes.draw do
  mount ::DiscourseFcmNotifications::Engine, at: '/fcm_notifications'
  scope path: '/sorumatik', module: 'discourse_fcm_notifications' do
    post '/study-rooms' => 'study_rooms#create'
    post '/study-rooms/join' => 'study_rooms#join'
    get '/study-rooms/:id' => 'study_rooms#show'
    post '/study-rooms/:id/leave' => 'study_rooms#leave'
    post '/study-rooms/:id/pomodoro/start' => 'study_rooms#pomodoro_start'
    post '/study-rooms/:id/pomodoro/pause' => 'study_rooms#pomodoro_pause'
    post '/study-rooms/:id/pomodoro/skip' => 'study_rooms#pomodoro_skip'
    get '/study-rooms/:id/events' => 'study_rooms#events'
    post '/question-matches' => 'study_features#question_matches'
    post '/topics/:topic_id/image-hash' => 'study_features#attach_image_hash'
    post '/study-events/batch' => 'study_features#study_events'
    get '/blackboard-solutions/:topic_id' => 'blackboard_solutions#show'
    post '/blackboard-solutions/:topic_id/cancel' => 'blackboard_solutions#cancel'
    post '/blackboard-solutions/:topic_id/generate' => 'blackboard_solutions#generate'
    post '/blackboard-solutions/:topic_id' => 'blackboard_solutions#store'
    post '/blackboard-solutions/:topic_id/audio' => 'blackboard_solutions#upload_audio'
    post '/blackboard-solutions/:topic_id/report' => 'step_reports#create'
    post '/blackboard-jobs/finished' => 'blackboard_jobs#finished'
    post '/payment-issues' => 'payment_issues#create'
    post '/ai-budget-alerts' => 'ai_budget_alerts#create'
    get '/lesson-topics/:topic_id' => 'blackboard_jobs#lesson_topic'
    get '/blackboard-quota' => 'blackboard_extras#quota'
    get '/blackboard-rewarded/ssv' => 'blackboard_extras#ssv'
    post '/blackboard-help' => 'blackboard_extras#help'
    post '/blackboard-share' => 'blackboard_extras#share'
    get '/blackboard-share/:token' => 'blackboard_extras#share_show'
    post '/share-links' => 'share_links#create'
    get '/weekly-recap' => 'weekly_recaps#show'
  end
  scope path: '/v', module: 'discourse_fcm_notifications', constraints: { code: /[A-Za-z0-9]{6,20}/ } do
    get '/:code' => 'share_links#show'
    get '/:code/image' => 'share_links#image'
  end
end
