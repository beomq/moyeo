bool isCompletedLifecycleResponse(Object? response) {
  if (response is! Map<Object?, Object?>) return false;
  return response.length == 1 && response['status'] == 'completed';
}
