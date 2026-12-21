"""Audio graph parsing retains transient observations instead of losing routes."""
import json
import unittest
from game_review_qa import pipewire_graph


class AudioGraph(unittest.TestCase):
    def test_single_dump_and_empty_graph(self):
        self.assertEqual(pipewire_graph(b' []\n'), [])
        self.assertEqual(pipewire_graph('[{"id":1}]'), [{"id":1}])

    def test_consecutive_arrays_preserve_transient_stream_and_route(self):
        stream = dict(id=7, type='PipeWire:Interface:Node', info=dict(props={'application.process.id':42}))
        route = dict(id=8, type='PipeWire:Interface:Link', info=dict(props={'link.output.node':7,'link.input.node':3}))
        removed = dict(id=7, info=None)
        output = json.dumps([stream,route])+'\n\n'+json.dumps([removed])+'\n[]\n'
        self.assertEqual(pipewire_graph(output), [stream,route,removed])

    def test_malformed_or_missing_graph_fails_closed(self):
        for output in ('', ' \n', '{}', '[1]', '[]\n[{', '[]\ninvalid'):
            with self.subTest(output=output), self.assertRaises((ValueError,json.JSONDecodeError)):
                pipewire_graph(output)


if __name__ == '__main__':
    unittest.main()
